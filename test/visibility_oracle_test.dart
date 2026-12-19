import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:invisible_world/geometry.dart';
import 'package:invisible_world/renderer.dart';

// This oracle intersects the eye ray with each face plane, then tests the
// intersection in that face's own plane. It does not use the renderer's
// eye-edge sweep planes, contour events, or cached endpoint counts.
int directRayCount(V3 point, V3 eye, List<Face3> faces) {
  var count = 0;
  final ray = point - eye;
  for (final face in faces) {
    final normal = face.normal;
    if (normal.dot(eye - face.vertices.first) <= 1e-8) continue;
    final denominator = normal.dot(ray);
    if (denominator.abs() < 1e-10) continue;
    final fraction = normal.dot(face.vertices.first - eye) / denominator;
    if (fraction <= 1e-8 || fraction >= 1 - 1e-8) continue;
    final hit = eye + ray * fraction;
    var inside = true;
    for (var i = 0; i < face.vertices.length; i++) {
      final a = face.vertices[i];
      final b = face.vertices[(i + 1) % face.vertices.length];
      if ((b - a).cross(hit - a).dot(normal) < -1e-8) {
        inside = false;
        break;
      }
    }
    if (inside) count++;
  }
  return count;
}

List<Face3> rotatedBox(V3 center, double size, double angle) {
  V3 vertex(double x, double y, double z) =>
      center +
      V3(
        (x * math.cos(angle) + z * math.sin(angle)) * size,
        y * size,
        (z * math.cos(angle) - x * math.sin(angle)) * size,
      );
  final a = vertex(-1, -1, -1), b = vertex(1, -1, -1);
  final c = vertex(1, 1, -1), d = vertex(-1, 1, -1);
  final e = vertex(-1, -1, 1), f = vertex(1, -1, 1);
  final g = vertex(1, 1, 1), h = vertex(-1, 1, 1);
  const color = Color(0xffffffff);
  return [
    Face3([a, d, c, b], color),
    Face3([e, f, g, h], color),
    Face3([a, e, h, d], color),
    Face3([b, c, g, f], color),
    Face3([a, b, f, e], color),
    Face3([d, h, g, c], color),
  ];
}

void main() {
  test('propagated QI agrees with independent direct-ray oracle', () {
    final random = math.Random(1967);
    for (var scene = 0; scene < 75; scene++) {
      final eye = V3(
        random.nextDouble() * 5 - 2.5,
        random.nextDouble() * 3 - 1.5,
        11,
      );
      // Depth separation keeps the boxes disjoint; target edges at z=0
      // cannot pierce their surfaces, satisfying the material-edge condition.
      final faces = <Face3>[];
      for (var layer = 0; layer < 3; layer++) {
        faces.addAll(
          rotatedBox(
            V3(
              random.nextDouble() * 3 - 1.5,
              random.nextDouble() - .5,
              2.0 + layer * 2.7,
            ),
            .4 + random.nextDouble() * .3,
            random.nextDouble() * math.pi,
          ),
        );
      }
      final a = V3(-7, random.nextDouble() * 3 - 1.5, 0);
      final b = V3(7, random.nextDouble() * 3 - 1.5, 0);
      final visibility = QuantitativeVisibility(faces, eye);
      final trace = visibility.trace(a, b);
      expect(trace.spans.first.start, 0);
      expect(trace.spans.last.end, 1);
      for (final span in trace.spans) {
        expect(span.count, greaterThanOrEqualTo(0));
        final midpoint = a + (b - a) * ((span.start + span.end) / 2);
        expect(
          span.count,
          directRayCount(midpoint, eye, faces),
          reason: 'scene $scene, interval ${span.start}–${span.end}',
        );
      }
      final next = b + const V3(-2, 2, 0);
      final continuation = visibility.trace(b, next);
      expect(continuation.reusedEndpoint, isTrue);
      for (final span in continuation.spans) {
        final midpoint = b + (next - b) * ((span.start + span.end) / 2);
        expect(
          span.count,
          directRayCount(midpoint, eye, faces),
          reason: 'scene $scene, connected edge continuation',
        );
      }
      for (var sample = 0; sample < 101; sample++) {
        final t = (sample + .31) / 102;
        final span = trace.spans.firstWhere((s) => t >= s.start && t <= s.end);
        expect(
          span.count,
          directRayCount(a + (b - a) * t, eye, faces),
          reason: 'scene $scene, sample $sample at $t',
        );
      }
    }
  });

  Face3 sheet(double left, double right, double z) => Face3([
    V3(left, -1, z),
    V3(right, -1, z),
    V3(right, 1, z),
    V3(left, 1, z),
  ], const Color(0xffffffff));

  test('distinct blockers with coincident silhouettes retain both counts', () {
    const eye = V3(0, 0, 10);
    final trace = QuantitativeVisibility([
      sheet(-.5, .5, 5),
      sheet(-.8, .8, 2),
    ], eye).trace(const V3(-3, 0, 0), const V3(3, 0, 0));
    expect(trace.spans.map((s) => s.count), [0, 2, 0]);
    expect(trace.crossings.map((s) => s.change), [2, -2]);
  });

  test('coincident exit and entry preserve the occlusion count', () {
    const eye = V3(0, 0, 10);
    final trace = QuantitativeVisibility([
      sheet(-1, 0, 5),
      sheet(0, 1.6, 2),
    ], eye).trace(const V3(-3, 0, 0), const V3(3, 0, 0));
    expect(trace.spans.map((s) => s.count), [0, 1, 0]);
    expect(trace.crossings.map((s) => s.change), [1, -1]);
  });
}
