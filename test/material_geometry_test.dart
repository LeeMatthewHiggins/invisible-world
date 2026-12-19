import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:invisible_world/geometry.dart';
import 'package:invisible_world/material_geometry.dart';
import 'package:invisible_world/world.dart';

import 'geometry_contract_test.dart' as audit;

Face3 squareX(double x) => Face3([
  V3(x, -1, -1),
  V3(x, 1, -1),
  V3(x, 1, 1),
  V3(x, -1, 1),
], const Color(0xffffffff));

void main() {
  test(
    'bounded face intersections partition a line; missing the face does not',
    () {
      final geometry = MaterialGeometry([squareX(0)]);
      expect(geometry.cuts(const V3(-2, 0, 0), const V3(2, 0, 0)), [0, .5, 1]);
      expect(geometry.cuts(const V3(-2, 2, 0), const V3(2, 2, 0)), [0, 1]);
      expect(geometry.cuts(const V3(0, 0, 0), const V3(2, 0, 0)), [0, 1]);
    },
  );

  test('distinct physical crossings on a long edge are not coalesced', () {
    final cuts = MaterialGeometry([
      squareX(0),
      squareX(1e-7),
    ]).cuts(const V3(-1e6, 0, 0), const V3(1e6, 0, 0));
    expect(cuts, hasLength(4));
    expect(cuts[2], greaterThan(cuts[1]));
    final physicalGap = (cuts[2] - cuts[1]) * 2e6;
    expect(physicalGap, closeTo(1e-7, 1e-9));
  });

  test('face subdivision leaves the geometric cut set unchanged', () {
    final f = squareX(.25), v = f.vertices;
    final triangles = [
      Face3([v[0], v[1], v[2]], f.color),
      Face3([v[0], v[2], v[3]], f.color),
    ];
    const a = V3(-2, 0, 0), b = V3(2, 0, 0);
    expect(
      MaterialGeometry(triangles).cuts(a, b),
      MaterialGeometry([f]).cuts(a, b),
    );
  });

  test('reversing a line reverses its geometric partition', () {
    final geometry = MaterialGeometry([squareX(-.6), squareX(.25)]);
    const a = V3(-2, 0, 0), b = V3(2, 0, 0);
    final forward = geometry.cuts(a, b), reverse = geometry.cuts(b, a);
    expect(forward, hasLength(reverse.length));
    for (var i = 0; i < forward.length; i++) {
      expect(forward[i], closeTo(1 - reverse[reverse.length - 1 - i], 1e-15));
    }
  });

  test('a hole is empty space, not a cut through an opaque face', () {
    final f = Face3(
      const [V3(-2, -2, 0), V3(2, -2, 0), V3(2, 2, 0), V3(-2, 2, 0)],
      const Color(0xffffffff),
      holes: const [
        [V3(-1, -1, 0), V3(-1, 1, 0), V3(1, 1, 0), V3(1, -1, 0)],
      ],
    );
    final geometry = MaterialGeometry([f]);
    expect(geometry.cuts(const V3(0, 0, -1), const V3(0, 0, 1)), [0, 1]);
    expect(geometry.cuts(const V3(1.5, 0, -1), const V3(1.5, 0, 1)), [
      0,
      .5,
      1,
    ]);
  });

  test('the original warped cliff quad is rejected before visibility', () {
    const a = V3(10.8, 0, .25);
    final angle = 2 * math.pi / 18, r = 1 + .028 * math.sin(3.7);
    final b = V3(
      math.cos(angle) * 10.8 * r,
      0,
      math.sin(angle) * 9.4 * r + .25,
    );
    final lowA = V3(a.x * .89, -2.4, a.z * .89),
        lowB = V3(b.x * .89, -2.62, b.z * .89);
    final warped = Face3([
      V3(a.x, -.24, a.z),
      V3(b.x, -.24, b.z),
      lowB,
      lowA,
    ], const Color(0xffffffff));
    expect(audit.planeError(warped), greaterThan(.05));
    expect(() => MaterialGeometry([warped]), throwsArgumentError);
  });

  test('every prepared world edge atom has no open-interior face piercing', () {
    final world = World();
    for (final time in [0.0, 1.3]) {
      world.time = time;
      final faces = world.faces;
      final geometry = MaterialGeometry(faces);
      final edges = audit.topology(faces);
      var insertedCuts = 0;
      for (final incident in edges.values) {
        final (a, b, _) = incident.first;
        final cuts = geometry.cuts(a, b);
        insertedCuts += cuts.length - 2;
        expect(cuts.first, 0);
        expect(cuts.last, 1);
        for (var ci = 1; ci < cuts.length; ci++) {
          expect(cuts[ci], greaterThan(cuts[ci - 1]));
          final start = a + (b - a) * cuts[ci - 1],
              end = a + (b - a) * cuts[ci];
          for (var fi = 0; fi < faces.length; fi++) {
            if (incident.any((e) => e.$3 == fi)) continue;
            expect(
              audit.properPiercing(start, end, faces[fi]),
              isFalse,
              reason:
                  'time $time edge-face ${incident.first.$3} atom $ci still pierces face $fi',
            );
          }
        }
      }
      expect(
        insertedCuts,
        greaterThan(200),
        reason: 'exercise real compound-model intersections',
      );
    }
  });
}
