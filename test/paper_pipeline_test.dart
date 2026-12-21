import 'dart:math' as math;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:invisible_world/geometry.dart';
import 'package:invisible_world/material_geometry.dart';
import 'package:invisible_world/renderer.dart';
import 'package:invisible_world/world.dart';

import 'visibility_oracle_test.dart' show rotatedBox;

String _point(V3 p) =>
    '${p.x == 0 ? 0 : p.x},${p.y == 0 ? 0 : p.y},${p.z == 0 ? 0 : p.z}';
String _edge(V3 a, V3 b) {
  final aa = _point(a), bb = _point(b);
  return aa.compareTo(bb) < 0 ? '$aa/$bb' : '$bb/$aa';
}

Map<String, List<(V3, V3, int)>> _edges(List<Face3> faces) {
  final edges = <String, List<(V3, V3, int)>>{};
  for (var fi = 0; fi < faces.length; fi++) {
    for (final loop in faces[fi].boundaries) {
      for (var i = 0; i < loop.length; i++) {
        final a = loop[i], b = loop[(i + 1) % loop.length];
        edges.putIfAbsent(_edge(a, b), () => []).add((a, b, fi));
      }
    }
  }
  return edges;
}

// Independent oracle: intersect the eye ray with each front-facing plane,
// then sum signed vertex angles in the face plane. No contour sweep,
// production parity routine, production visibility helper, or edge cache is
// used. Connected coplanar polygons form one surface sheet; distinct sheets
// are never identified by rounded plane coefficients.
class _RayOracle {
  final List<Face3> faces;
  final V3 eye;
  final List<int> sheets;
  late final List<int> front;
  _RayOracle(this.faces, this.eye)
    : sheets = List.generate(faces.length, (i) => i) {
    int root(int i) {
      while (sheets[i] != i) {
        i = sheets[i];
      }
      return i;
    }

    for (final edge in _edges(faces).values) {
      if (edge.length != 2) continue;
      final ai = edge[0].$3, bi = edge[1].$3;
      final a = faces[ai], b = faces[bi];
      if (a.normal.dot(b.normal) > 1 - 1e-12 &&
          b.vertices.every(
            (p) => a.normal.dot(p - a.vertices.first).abs() < 1e-10,
          )) {
        sheets[root(bi)] = root(ai);
      }
    }
    for (var i = 0; i < sheets.length; i++) {
      sheets[i] = root(i);
    }
    front = [
      for (var i = 0; i < faces.length; i++)
        if (faces[i].normal.dot(eye - faces[i].vertices.first) > 0) i,
    ];
  }
  int count(V3 point) {
    final hits = <int>{};
    final ray = point - eye;
    for (final i in front) {
      final f = faces[i], n = f.normal;
      final d = n.dot(ray);
      if (d == 0) continue;
      final t = n.dot(f.vertices.first - eye) / d;
      // Exclude the target's own incident planes, allowing the last few ulps
      // of ray/plane roundoff. Our thin-sheet fixture remains >1e-8 in depth.
      if (t <= 1e-11 || t >= 1 - 1e-11) continue;
      if (_containsByAngles(eye + ray * t, f)) hits.add(sheets[i]);
    }
    return hits.length;
  }
}

bool _containsByAngles(V3 point, Face3 face) {
  final n = face.normal;
  final axis = n.x.abs() > n.y.abs() && n.x.abs() > n.z.abs()
      ? 0
      : n.y.abs() > n.z.abs()
      ? 1
      : 2;
  Offset project(V3 p) => axis == 0
      ? Offset(p.y, p.z)
      : axis == 1
      ? Offset(p.x, p.z)
      : Offset(p.x, p.y);
  final p = project(point);
  var winding = 0.0;
  for (final loop in face.boundaries) {
    for (var i = 0; i < loop.length; i++) {
      final a = project(loop[i]) - p,
          b = project(loop[(i + 1) % loop.length]) - p;
      final cross = a.dx * b.dy - a.dy * b.dx, dot = a.dx * b.dx + a.dy * b.dy;
      if (cross.abs() < 1e-11 && dot <= 0) return true;
      winding += math.atan2(cross, dot);
    }
  }
  return winding.abs() > math.pi;
}

List<Face3> _orientedPhysicalFaces(List<Face3> input, V3 eye) => [
  for (final f in input)
    if (f.doubleSided && f.normal.dot(eye - f.vertices.first) < 0)
      Face3(
        f.vertices.reversed.toList(),
        holes: [for (final h in f.holes) h.reversed.toList()],
        tag: f.tag,
      )
    else
      f,
];

void _assertSpans(
  List<QiSpan> spans,
  V3 a,
  V3 b,
  _RayOracle oracle,
  String reason,
) {
  expect(spans.first.start, 0, reason: reason);
  expect(spans.last.end, 1, reason: reason);
  for (var i = 0; i < spans.length; i++) {
    final span = spans[i];
    expect(span.end, greaterThan(span.start), reason: reason);
    expect(span.count, greaterThanOrEqualTo(0), reason: reason);
    if (i > 0) expect(span.start, spans[i - 1].end, reason: reason);
    final t = (span.start + span.end) / 2, p = a + (b - a) * t;
    expect(
      span.count,
      oracle.count(p),
      reason:
          '$reason span ${span.start}..${span.end}; point (${p.x},${p.y},${p.z})',
    );
  }
}

void _assertContourProvenance(
  QiTrace trace,
  V3 a,
  V3 b,
  V3 eye,
  List<Face3> faces,
  String reason,
) {
  expect(trace.spans.length, trace.crossings.length + 1, reason: reason);
  final boundaryEdges = _edges(faces);
  for (var i = 0; i < trace.crossings.length; i++) {
    final event = trace.crossings[i];
    expect(event.contours, isNotEmpty, reason: reason);
    expect(trace.spans[i].end, event.t, reason: reason);
    expect(trace.spans[i + 1].start, event.t, reason: reason);
    expect(
      trace.spans[i + 1].count - trace.spans[i].count,
      event.change,
      reason: reason,
    );
    final point = a + (b - a) * event.t;
    final ray = point - eye;
    for (final contour in event.contours) {
      expect(
        boundaryEdges.containsKey(_edge(contour.a, contour.b)),
        isTrue,
        reason: reason,
      );
      expect(faces.contains(contour.face), isTrue, reason: reason);
      // Independently project the target point to the source face and check
      // that it actually lies on the reported finite, nearer contour segment.
      final n = contour.face.normal;
      final depth = n.dot(contour.a - eye) / n.dot(ray);
      expect(depth, greaterThan(0), reason: reason);
      expect(depth, lessThan(1), reason: reason);
      final hit = eye + ray * depth;
      final edge = contour.b - contour.a;
      final u = (hit - contour.a).dot(edge) / edge.dot(edge);
      expect(u, inInclusiveRange(-1e-7, 1 + 1e-7), reason: reason);
      expect(
        (hit - (contour.a + edge * u)).length,
        lessThan(1e-7),
        reason: reason,
      );
    }
  }
}

void main() {
  test(
    'concave L face seeds QI inside its left leg instead of its convex kernel',
    () {
      final f = Face3(const [
        V3(-2, -2, 5),
        V3(2, -2, 5),
        V3(2, -1, 5),
        V3(-1, -1, 5),
        V3(-1, 2, 5),
        V3(-2, 2, 5),
      ]);
      const eye = V3(0, 0, 10), a = V3(-3.1, .8, 0), b = V3(-2.9, 1.2, 0);
      final spans = QuantitativeVisibility([f], eye).trace(a, b).spans;
      expect(spans.map((s) => s.count), [1]);
      _assertSpans(spans, a, b, _RayOracle([f], eye), 'concave L');
    },
  );

  test(
    'a hole produces visible-hidden-visible-hidden-visible contour intervals',
    () {
      final f = Face3(
        const [V3(-2, -1, 5), V3(2, -1, 5), V3(2, 1, 5), V3(-2, 1, 5)],
        holes: const [
          [V3(-.5, -.5, 5), V3(-.5, .5, 5), V3(.5, .5, 5), V3(.5, -.5, 5)],
        ],
      );
      const eye = V3(0, 0, 10), a = V3(-6, .1, 0), b = V3(6, .1, 0);
      final spans = QuantitativeVisibility([f], eye).trace(a, b).spans;
      expect(spans.map((s) => s.count), [0, 1, 0, 1, 0]);
      _assertSpans(spans, a, b, _RayOracle([f], eye), 'hole');
    },
  );

  test('two front sheets only 4e-7 apart remain separate occluders', () {
    Face3 sheet(double z) =>
        Face3([V3(-1, -1, z), V3(1, -1, z), V3(1, 1, z), V3(-1, 1, z)]);
    final faces = [sheet(5), sheet(5.0000004)];
    const eye = V3(0, 0, 10), a = V3(-3, .1, 0), b = V3(3, .1, 0);
    final spans = QuantitativeVisibility(faces, eye).trace(a, b).spans;
    expect(spans.map((s) => s.count), [0, 1, 2, 1, 0]);
    _assertSpans(spans, a, b, _RayOracle(faces, eye), 'near-coincident sheets');
  });

  test(
    'separated closed boxes use contour propagation without geometric repair',
    () {
      final faces = [
        ...rotatedBox(const V3(0, 0, 2), 1, .23),
        ...rotatedBox(const V3(3.6, .2, 2.4), 1.1, -.3),
      ];
      expect(auditMaterialGeometry(faces).issues, isEmpty);
      var probes = 0;
      for (final eye in const [V3(5, 3, 9), V3(-4, -2, 8), V3(1, 4, -8)]) {
        final engine = QuantitativeVisibility(faces, eye),
            oracle = _RayOracle(faces, eye);
        for (final edges in _edges(faces).values) {
          final (a, b, _) = edges.first;
          final spans = engine.trace(a, b).spans;
          _assertSpans(
            spans,
            a,
            b,
            oracle,
            'separated boxes, eye ${_point(eye)}, edge ${_edge(a, b)}',
          );
          probes += spans.length;
        }
      }
      expect(probes, greaterThan(72));
    },
  );

  test(
    'sampled playground spans match direct rays and cite actual nearer contours',
    () {
      final world = World();
      var probes = 0, edgesChecked = 0;
      for (final time in [0.0, 1.3]) {
        world.time = time;
        final audit = auditMaterialGeometry(world.faces);
        expect(
          audit.issues,
          isEmpty,
          reason: 'time $time: ${audit.issues.take(12).join('; ')}',
        );
        for (final eye in const [
          V3(13.4, 10.7, 22.3),
          V3(15.7, -8.4, 18.3),
          V3(-18.2, -6.7, 10.1),
          V3(-11.4, 12.6, -21.7),
        ]) {
          final faces = _orientedPhysicalFaces(world.faces, eye);
          final engine = QuantitativeVisibility(faces, eye),
              oracle = _RayOracle(faces, eye);
          final candidates = _edges(faces).values.where((edge) {
            if (!edge.any(
              (e) =>
                  faces[e.$3].normal.dot(eye - faces[e.$3].vertices.first) > 0,
            )) {
              return false;
            }
            return !(edge.length == 2 &&
                (faces[edge[0].$3].normal - faces[edge[1].$3].normal).length <
                    1e-10);
          }).toList();
          for (var sample = 0; sample < 160; sample++) {
            final index = (sample * candidates.length / 160).floor();
            final (a, b, fi) = candidates[index].first;
            final trace = engine.trace(a, b, inspectContours: true);
            final spans = trace.spans;
            _assertContourProvenance(
              trace,
              a,
              b,
              eye,
              faces,
              'time $time face $fi',
            );
            _assertSpans(
              spans,
              a,
              b,
              oracle,
              'time $time eye ${_point(eye)} face $fi edge ${_edge(a, b)}',
            );
            probes += spans.length;
            edgesChecked++;
          }
        }
      }
      expect(edgesChecked, 1280);
      expect(probes, greaterThanOrEqualTo(1280));
      debugPrint(
        'Independent full-world pipeline check: $edgesChecked material edges, $probes interval midpoints.',
      );
    },
  );
}
