import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:invisible_world/geometry.dart';
import 'package:invisible_world/material_geometry.dart';
import 'package:invisible_world/paper_membership.dart';
import 'package:invisible_world/world.dart';

// The pre-index exhaustive scan, independent of production hierarchy filters.
class _ExhaustiveCuts {
  final List<_OriginalBounds> bounds;
  _ExhaustiveCuts(List<Face3> faces)
    : bounds = faces.map(_OriginalBounds.new).toList();
  List<double> cuts(V3 a, V3 b) {
    final result = <double>[0, 1];
    final lo = V3(math.min(a.x, b.x), math.min(a.y, b.y), math.min(a.z, b.z));
    final hi = V3(math.max(a.x, b.x), math.max(a.y, b.y), math.max(a.z, b.z));
    for (final bound in bounds) {
      if (!bound.overlaps(lo, hi)) continue;
      final face = bound.face, n = face.normal, o = face.vertices.first;
      final da = n.dot(a - o), db = n.dot(b - o);
      if (da.abs() <= bound.roundoff ||
          db.abs() <= bound.roundoff ||
          da.sign == db.sign) {
        continue;
      }
      final t = da / (da - db);
      if (t <= 0 || t >= 1) continue;
      if (locateInFace(a + (b - a) * t, face) != BoundaryLocation.outside) {
        result.add(t);
      }
    }
    result.sort();
    final unique = <double>[];
    for (final t in result) {
      if (unique.isEmpty || t != unique.last) unique.add(t);
    }
    return unique;
  }
}

class _OriginalBounds {
  final Face3 face;
  final V3 lo, hi;
  final double roundoff;
  _OriginalBounds(this.face)
    : roundoff = faceRoundoff(face),
      lo = V3(
        face.vertices.map((v) => v.x).reduce(math.min),
        face.vertices.map((v) => v.y).reduce(math.min),
        face.vertices.map((v) => v.z).reduce(math.min),
      ),
      hi = V3(
        face.vertices.map((v) => v.x).reduce(math.max),
        face.vertices.map((v) => v.y).reduce(math.max),
        face.vertices.map((v) => v.z).reduce(math.max),
      );
  bool overlaps(V3 a, V3 b) =>
      a.x <= hi.x + roundoff &&
      b.x >= lo.x - roundoff &&
      a.y <= hi.y + roundoff &&
      b.y >= lo.y - roundoff &&
      a.z <= hi.z + roundoff &&
      b.z >= lo.z - roundoff;
}

List<(V3, V3)> _edges(List<Face3> faces) {
  final result = <(V3, V3)>[], seen = <String>{};
  String key(V3 v) =>
      '${v.x == 0 ? 0 : v.x},${v.y == 0 ? 0 : v.y},${v.z == 0 ? 0 : v.z}';
  for (final face in faces) {
    for (final loop in face.boundaries) {
      for (var i = 0; i < loop.length; i++) {
        final a = loop[i],
            b = loop[(i + 1) % loop.length],
            ak = key(a),
            bk = key(b);
        if (seen.add(ak.compareTo(bk) <= 0 ? '$ak/$bk' : '$bk/$ak')) {
          result.add((a, b));
        }
      }
    }
  }
  return result;
}

Face3 _sheet(double x, double halfSize) => Face3([
  V3(x, -halfSize, -halfSize),
  V3(x, halfSize, -halfSize),
  V3(x, halfSize, halfSize),
  V3(x, -halfSize, halfSize),
], const Color(0xffffffff));
void main() {
  test(
    'indexed cuts exactly match exhaustive scan on world and clipped edges',
    () {
      final world = World();
      var comparisons = 0, expectedComparisons = 0;
      for (final time in [0.0, 1.3]) {
        world.time = time;
        final faces = world.faces,
            indexed = MaterialGeometry(faces),
            exhaustive = _ExhaustiveCuts(faces);
        final edges = _edges(faces);
        expect(edges, isNotEmpty);
        expectedComparisons += edges.length * 3;
        for (final e in edges) {
          final a = e.$1,
              b = e.$2,
              direction = b - a,
              ca = a + direction * .173,
              cb = a + direction * .821;
          for (final q in [(a, b), (ca, cb), (cb, ca)]) {
            expect(indexed.cuts(q.$1, q.$2), exhaustive.cuts(q.$1, q.$2));
            comparisons++;
          }
        }
      }
      expect(comparisons, expectedComparisons);
    },
  );
  test(
    'index preserves coincident cuts with duplicate and reordered faces',
    () {
      final faces = [for (var i = 0; i < 32; i++) _sheet((i - 16) * .125, 1)];
      faces.addAll([faces[0], faces[8], faces[31]]);
      for (final order in [
        faces,
        faces.reversed.toList(),
        [...faces]..shuffle(math.Random(1967)),
      ]) {
        final indexed = MaterialGeometry(order),
            exhaustive = _ExhaustiveCuts(order);
        for (final y in [-1.0, 0.0, 1.0, 1.0 + 1e-14]) {
          final a = V3(-3, y, 0), b = V3(3, y, 0);
          expect(indexed.cuts(a, b), exhaustive.cuts(a, b));
          expect(indexed.cuts(b, a), exhaustive.cuts(b, a));
        }
      }
    },
  );
  test('node unions retain original expanded bounds at extreme scales', () {
    for (final scale in [1.0, 1e100]) {
      final halfSize = scale == 1 ? 1e-70 : 1e20,
          faces = [
            for (var i = 0; i < 32; i++) _sheet((i - 16) * scale, halfSize),
          ];
      final indexed = MaterialGeometry(faces),
          exhaustive = _ExhaustiveCuts(faces);
      for (final y in [
        0.0,
        halfSize,
        halfSize * 2,
        faceRoundoff(faces.last) * .5,
      ]) {
        final a = V3(-20 * scale, y, 0), b = V3(20 * scale, y, 0);
        expect(indexed.cuts(a, b), exhaustive.cuts(a, b));
      }
    }
  });
  test('indexed partitioning still treats internal hole loops as empty', () {
    final faces = [
      for (var i = 0; i < 24; i++)
        Face3(
          [
            V3(-2, -2, i.toDouble()),
            V3(2, -2, i.toDouble()),
            V3(2, 2, i.toDouble()),
            V3(-2, 2, i.toDouble()),
          ],
          const Color(0xffffffff),
          holes: [
            [
              V3(-1, -1, i.toDouble()),
              V3(-1, 1, i.toDouble()),
              V3(1, 1, i.toDouble()),
              V3(1, -1, i.toDouble()),
            ],
          ],
        ),
    ];
    final indexed = MaterialGeometry(faces),
        exhaustive = _ExhaustiveCuts(faces);
    for (final x in [0.0, 1.0, 1.5, 2.0, 2.0 + 1e-13]) {
      final a = V3(x, 0, -1), b = V3(x, 0, 24);
      expect(indexed.cuts(a, b), exhaustive.cuts(a, b));
    }
    expect(indexed.cuts(const V3(0, 0, -1), const V3(0, 0, 24)), [0, 1]);
    expect(
      indexed.cuts(const V3(1.5, 0, -1), const V3(1.5, 0, 24)),
      hasLength(26),
    );
  });
}
