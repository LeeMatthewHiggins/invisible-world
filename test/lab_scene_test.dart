import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:invisible_world/demo_selection.dart';
import 'package:invisible_world/geometry.dart';
import 'package:invisible_world/lab.dart';
import 'package:invisible_world/material_geometry.dart';
import 'package:invisible_world/renderer.dart';
import 'package:invisible_world/ui/lab_inspection.dart';

typedef PointKey = (double, double, double);

PointKey _point(V3 p) => (p.x, p.y, p.z);

// Analytic ray intersections for this fixture's eight surface patches. This
// oracle uses neither the produced faces, polygon membership, nor contours.
int _lRayCount(V3 eye, V3 point) {
  final ray = point - eye;
  var count = 0;
  bool between(double value, double a, double b) => value > a && value < b;
  bool inCap(V3 p) =>
      (between(p.x, -2, 2) && between(p.z, 0, 1)) ||
      (between(p.x, -2, -1) && between(p.z, 0, 4));
  void patch(
    double origin,
    double direction,
    double plane,
    int outward,
    bool Function(V3) contains,
  ) {
    if ((origin - plane) * outward <= 0 || direction == 0) return;
    final depth = (plane - origin) / direction;
    if (depth > 0 && depth < 1 && contains(eye + ray * depth)) count++;
  }

  patch(eye.y, ray.y, -1.2, -1, inCap);
  patch(eye.y, ray.y, 1.2, 1, inCap);
  bool inHeight(V3 p) => between(p.y, -1.2, 1.2);
  patch(eye.z, ray.z, 0, -1, (p) => inHeight(p) && between(p.x, -2, 2));
  patch(eye.x, ray.x, 2, 1, (p) => inHeight(p) && between(p.z, 0, 1));
  patch(eye.z, ray.z, 1, 1, (p) => inHeight(p) && between(p.x, -1, 2));
  patch(eye.x, ray.x, -1, 1, (p) => inHeight(p) && between(p.z, 1, 4));
  patch(eye.z, ray.z, 4, 1, (p) => inHeight(p) && between(p.x, -2, -1));
  patch(eye.x, ray.x, -2, -1, (p) => inHeight(p) && between(p.z, 0, 4));
  return count;
}

Camera3 _camera(double yaw, double pitch) => Camera3.orbit(
  target: const V3(0, 0, 1),
  yaw: yaw,
  pitch: pitch,
  radius: 14,
);

void _assertResponsibleContour(QiCrossing event, QiContour contour, V3 eye) {
  final point = probeStart + (probeEnd - probeStart) * event.t;
  final ray = point - eye, normal = contour.face.normal;
  final depth = normal.dot(contour.a - eye) / normal.dot(ray);
  expect(depth, greaterThan(0));
  expect(
    depth,
    lessThan(1),
    reason: 'The contour must be nearer than the probe',
  );
  final hit = eye + ray * depth, edge = contour.b - contour.a;
  final parameter = (hit - contour.a).dot(edge) / edge.dot(edge);
  expect(parameter, inInclusiveRange(0, 1));
  expect((hit - contour.a - edge * parameter).length, lessThan(1e-10));
}

void main() {
  test('L-solid is one closed, coherently wound shell with a concave cap', () {
    final faces = concaveSolidFaces();
    expect(faces, hasLength(8));
    final edges = <(PointKey, PointKey), List<int>>{};
    for (var fi = 0; fi < faces.length; fi++) {
      final loop = faces[fi].vertices;
      for (var i = 0; i < loop.length; i++) {
        edges
            .putIfAbsent((
              _point(loop[i]),
              _point(loop[(i + 1) % loop.length]),
            ), () => [])
            .add(fi);
      }
    }
    expect(edges, hasLength(36));
    final connected = <int>{0};
    for (var pass = 0; pass < faces.length; pass++) {
      for (final edge in edges.entries) {
        expect(edge.value, hasLength(1));
        final opposite = edges[(edge.key.$2, edge.key.$1)];
        expect(opposite, hasLength(1));
        if (connected.contains(edge.value.single)) {
          connected.add(opposite!.single);
        }
      }
    }
    expect(connected.length, faces.length);
    final cap = faces.first;
    final turns = [
      for (var i = 0; i < cap.vertices.length; i++)
        (cap.vertices[(i + 1) % 6] - cap.vertices[i])
            .cross(cap.vertices[(i + 2) % 6] - cap.vertices[(i + 1) % 6])
            .dot(cap.normal),
    ];
    expect(turns.any((turn) => turn < 0), isTrue);
    expect(turns.any((turn) => turn > 0), isTrue);
  });

  test('all lab solids and the probe satisfy the material-line contract', () {
    for (final scene in LabScene.values) {
      final audit = auditMaterialGeometry(
        labScene(scene),
        lines: const [MaterialLine(probeStart, probeEnd)],
      );
      expect(audit.isValid, isTrue, reason: '${scene.name}: ${audit.issues}');
    }
  });

  test('L-solid inspection identifies a hidden contour causing QI 1 → 2', () {
    final faces = concaveSolidFaces();
    final eye = _camera(-.68, .3).position;
    final engine = QuantitativeVisibility(faces, eye);
    final trace = engine.trace(probeStart, probeEnd, inspectContours: true);
    expect(trace.spans.map((span) => span.count), [0, 1, 2, 1]);
    final selected = LabInspection(trace, .64);
    expect(selected.span.count, 2);
    expect(selected.before, 1);
    expect(selected.after, 2);
    expect(selected.event!.change, 1);
    expect(selected.event!.contours, hasLength(1));
    final contour = selected.event!.contours.single;
    expect(contour.face.tag, 'l-notch');
    final contourTrace = engine.trace(
      contour.a,
      contour.b,
      reuseEndpoint: false,
    );
    expect(contourTrace.spans.every((span) => span.count > 0), isTrue);
    expect(_lRayCount(eye, contour.a + (contour.b - contour.a) * .5), 1);
    for (final event in trace.crossings) {
      expect(event.contours, isNotEmpty);
      for (final source in event.contours) {
        _assertResponsibleContour(event, source, eye);
      }
    }
  });

  test('L-solid probe counts match analytic rays throughout a camera tour', () {
    final faces = concaveSolidFaces();
    var testedSpans = 0, doubleHiddenSpans = 0;
    for (final pitch in [-.35, .12, .3, .9, 1.15]) {
      for (var step = 0; step < 48; step++) {
        final eye = _camera(.0173 + step * math.pi / 24, pitch).position;
        final trace = QuantitativeVisibility(
          faces,
          eye,
        ).trace(probeStart, probeEnd);
        expect(trace.spans.first.start, 0);
        expect(trace.spans.last.end, 1);
        for (final span in trace.spans) {
          expect(span.end, greaterThan(span.start));
          for (final fraction in [.2, .5, .8]) {
            final t = span.start + (span.end - span.start) * fraction;
            final point = probeStart + (probeEnd - probeStart) * t;
            expect(
              span.count,
              _lRayCount(eye, point),
              reason: 'yaw step $step, pitch $pitch, probe $t',
            );
          }
          testedSpans++;
          if (span.count == 2) doubleHiddenSpans++;
        }
      }
    }
    expect(testedSpans, greaterThan(240));
    expect(doubleHiddenSpans, greaterThan(0));
  });

  group('probe inspection', () {
    const trace = QiTrace(
      0,
      [QiCrossing(.25, 1), QiCrossing(.75, -1)],
      [QiSpan(0, .25, 0), QiSpan(.25, .75, 1), QiSpan(.75, 1, 0)],
      false,
    );
    test('an exact event selects the following half-open span', () {
      expect(LabInspection(trace, .25).spanIndex, 1);
      expect(LabInspection(trace, .75).spanIndex, 2);
      expect(LabInspection(trace, 1).spanIndex, 2);
    });
    test('nearest event preserves its signed before and after counts', () {
      final entry = LabInspection(trace, .3), exit = LabInspection(trace, .9);
      expect(entry.eventIndex, 0);
      expect((entry.before, entry.after), (0, 1));
      expect(exit.eventIndex, 1);
      expect((exit.before, exit.after), (1, 0));
      expect(LabInspection(trace, .5).eventIndex, 0);
    });
    test('a constant trace has a span and no event', () {
      final selected = LabInspection(
        const QiTrace(2, [], [QiSpan(0, 1, 2)], false),
        .4,
      );
      expect(selected.span.count, 2);
      expect(selected.event, isNull);
      expect(selected.before, isNull);
      expect(selected.after, isNull);
    });
  });
}
