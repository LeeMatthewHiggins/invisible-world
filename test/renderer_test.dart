import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:invisible_world/geometry.dart';
import 'package:invisible_world/renderer.dart';
import 'support/legacy_interval_visibility.dart';

const white = Color(0xffffffff);

List<Face3> box(double x, double y, double z, double w, double h, double d) {
  final a = V3(x - w / 2, y - h / 2, z - d / 2),
      b = V3(x + w / 2, y - h / 2, z - d / 2);
  final c = V3(x + w / 2, y + h / 2, z - d / 2),
      e = V3(x - w / 2, y + h / 2, z - d / 2);
  final f = V3(x - w / 2, y - h / 2, z + d / 2),
      g = V3(x + w / 2, y - h / 2, z + d / 2);
  final i = V3(x + w / 2, y + h / 2, z + d / 2),
      j = V3(x - w / 2, y + h / 2, z + d / 2);
  return [
    Face3([a, e, c, b], white),
    Face3([f, g, i, j], white),
    Face3([a, f, j, e], white),
    Face3([b, c, i, g], white),
    Face3([a, b, g, f], white),
    Face3([e, j, i, c], white),
  ];
}

List<Face3> triangulate(List<Face3> faces) => [
  for (final f in faces)
    for (var i = 1; i < f.vertices.length - 1; i++)
      Face3([f.vertices[0], f.vertices[i], f.vertices[i + 1]], f.color),
];

// Independent reference: intersect the eye-to-point ray with each front-facing
// face plane, then test the hit against that face's world-space polygon edges.
int rayReference(V3 point, List<Face3> faces, V3 eye) {
  final hitDepths = <int>{};
  final ray = point - eye;
  for (final f in faces) {
    final n = f.normal;
    if (n.dot(eye - f.vertices[0]) <= 1e-8) continue;
    final denominator = n.dot(ray);
    if (denominator.abs() < 1e-10) continue;
    final t = n.dot(f.vertices[0] - eye) / denominator;
    if (t <= 1e-8 || t >= 1 - 1e-8) continue;
    final hit = eye + ray * t;
    var inside = true;
    for (var i = 0; i < f.vertices.length; i++) {
      final a = f.vertices[i], b = f.vertices[(i + 1) % f.vertices.length];
      if ((b - a).cross(hit - a).dot(n) < -1e-8) {
        inside = false;
        break;
      }
    }
    if (inside) hitDepths.add((t * 1e8).round());
  }
  return hitDepths.length;
}

List<Face3> concaveL() {
  final faces = [
    ...box(0.5, 0, 0.5, 1, 2, 1),
    ...box(1.5, 0, 0.5, 1, 2, 1),
    ...box(0.5, 0, 1.5, 1, 2, 1),
  ];
  final byVertices = <String, List<Face3>>{};
  for (final f in faces) {
    final keys = [for (final p in f.vertices) '${p.x},${p.y},${p.z}']..sort();
    byVertices.putIfAbsent(keys.join('/'), () => []).add(f);
  }
  return [
    for (final group in byVertices.values)
      if (group.length == 1) group.single,
  ];
}

void main() {
  const eye = V3(0, 0, 10);
  const a = V3(-6, 0, 0), b = V3(6, 0, 0);

  test('unobstructed edge has QI zero', () {
    final trace = QuantitativeVisibility([], eye).trace(a, b);
    expect(trace.seed, 0);
    expect(trace.crossings, isEmpty);
    expect(trace.spans.single.count, 0);
  });

  test('one opaque box changes QI 0,1,0 at exact silhouette crossings', () {
    final visibility = QuantitativeVisibility(box(0, 0, 4, 2, 2, 1), eye);
    final trace = visibility.trace(a, b);
    expect(trace.spans.map((s) => s.count), [0, 1, 0]);
    // The front plane is z=4.5: its x=+/-1 projects onto x=+/-10/5.5.
    expect(trace.crossings[0].t, closeTo((6 - 10 / 5.5) / 12, 1e-8));
    expect(trace.crossings[1].t, closeTo((6 + 10 / 5.5) / 12, 1e-8));
    expect(trace.crossings.map((e) => e.change), [1, -1]);
  });

  test('two overlapping silhouettes propagate 0,1,2,1,0', () {
    final faces = [
      ...box(-0.75, 0, 3.8, 2, 2, 0.5),
      ...box(0.55, 0, 6, 1.3, 1.8, 0.5),
    ];
    final trace = QuantitativeVisibility(faces, eye).trace(a, b);
    expect(trace.spans.map((s) => s.count), [0, 1, 2, 1, 0]);
    expect(trace.crossings.map((e) => e.change), [1, 1, -1, -1]);
  });

  test('reversing edge reverses spans and signed events', () {
    final faces = [
      ...box(-0.75, 0, 3.8, 2, 2, 0.5),
      ...box(0.55, 0, 6, 1.3, 1.8, 0.5),
    ];
    final forward = QuantitativeVisibility(faces, eye).trace(a, b);
    final reverse = QuantitativeVisibility(faces, eye).trace(b, a);
    expect(
      reverse.spans.map((s) => s.count),
      forward.spans.reversed.map((s) => s.count),
    );
    for (var i = 0; i < forward.crossings.length; i++) {
      final r = reverse.crossings[reverse.crossings.length - 1 - i];
      expect(r.t, closeTo(1 - forward.crossings[i].t, 1e-8));
      expect(r.change, -forward.crossings[i].change);
    }
  });

  test('triangulation does not introduce contours or double count sheets', () {
    final faces = box(0, 0, 4, 2, 2, 1);
    final original = QuantitativeVisibility(faces, eye);
    final triangles = QuantitativeVisibility(triangulate(faces), eye);
    expect(triangles.contourCount, original.contourCount);
    final trace = triangles.trace(a, b);
    expect(trace.spans.map((s) => s.count), [0, 1, 0]);
    expect(trace.crossings.length, 2);
  });

  test('a hidden contour still changes QI while edge is invisible', () {
    final faces = [...box(0, 0, 7, 3, 3, 0.5), ...box(0, 0, 4, 1, 1, 0.5)];
    final trace = QuantitativeVisibility(faces, eye).trace(a, b);
    expect(trace.spans.map((s) => s.count), [0, 1, 2, 1, 0]);
  });

  test('an object behind the target edge never occludes it', () {
    final trace = QuantitativeVisibility(
      box(0, 0, -4, 3, 3, 2),
      eye,
    ).trace(a, b);
    expect(trace.spans.map((s) => s.count), [0]);
  });

  test(
    'rotating cube retains valid visibility and triangulation invariance',
    () {
      for (final angle in [0.2, 0.6, 1.1]) {
        V3 rotate(V3 p) => V3(
          p.x * math.cos(angle) + (p.z - 4) * math.sin(angle),
          p.y,
          4 - p.x * math.sin(angle) + (p.z - 4) * math.cos(angle),
        );
        final faces = [
          for (final f in box(0, 0, 4, 2, 2, 2))
            Face3(f.vertices.map(rotate).toList(), white),
        ];
        final trace = QuantitativeVisibility(faces, eye).trace(a, b);
        final tri = QuantitativeVisibility(triangulate(faces), eye).trace(a, b);
        expect(trace.spans.map((s) => s.count), [0, 1, 0]);
        expect(tri.spans.map((s) => s.count), [0, 1, 0]);
        expect(tri.crossings[0].t, closeTo(trace.crossings[0].t, 1e-8));
      }
    },
  );

  test('camera motion preserves nonnegative binary QI for a single box', () {
    for (final x in [-3.0, -1.0, 0.0, 1.0, 3.0]) {
      final trace = QuantitativeVisibility(
        box(0, 0, 4, 2, 2, 1),
        V3(x, 1, 10),
      ).trace(a, b);
      expect(trace.spans.map((s) => s.count), [0, 1, 0]);
    }
  });

  test('regular connected endpoints reuse their QI seed', () {
    final visibility = QuantitativeVisibility(box(0, 0, 4, 2, 2, 1), eye);
    visibility.trace(a, const V3(0, 0, 0));
    final continuation = visibility.trace(const V3(0, 0, 0), b);
    expect(continuation.reusedEndpoint, isTrue);
    expect(continuation.seed, 1);
    expect(continuation.spans.map((s) => s.count), [1, 0]);
  });

  test('projected vertex tangency does not invent an occlusion interval', () {
    final face = Face3([
      const V3(-1, -1, 0),
      const V3(1, -1, 0),
      const V3(1, 1, 0),
      const V3(-1, 1, 0),
    ], white);
    final trace = QuantitativeVisibility([
      face,
    ], eye).trace(const V3(-2.2, 0, -1), const V3(0, 2.2, -1));
    expect(trace.spans.map((s) => s.count), [0]);
    expect(trace.crossings, isEmpty);
    expect(trace.cornerCorrections, 1);
    expect(trace.cornerReseeds, 0);
  });

  test('entering exactly through a contour vertex counts once', () {
    final face = Face3([
      const V3(-1, -1, 0),
      const V3(1, -1, 0),
      const V3(1, 1, 0),
      const V3(-1, 1, 0),
    ], white);
    final trace = QuantitativeVisibility([
      face,
    ], eye).trace(const V3(-2.2, 2.2, -1), const V3(0, 0, -1));
    expect(trace.spans.map((s) => s.count), [0, 1]);
    expect(trace.crossings.single.change, 1);
    expect(trace.cornerCorrections, 1);
    expect(trace.cornerReseeds, 0);
  });

  test('propagated spans agree with independent ray-plane visibility', () {
    final random = math.Random(1967);
    final faces = [
      ...box(-0.75, 0, 3.8, 2, 2, 0.5),
      ...box(0.55, 0, 6, 1.3, 1.8, 0.5),
    ];
    for (var view = 0; view < 40; view++) {
      final eye = V3(
        random.nextDouble() * 6 - 3,
        random.nextDouble() * 3 - 1.5,
        10,
      );
      final a = V3(-6, random.nextDouble() * 4 - 2, 0);
      final b = V3(6, random.nextDouble() * 4 - 2, 0);
      final trace = QuantitativeVisibility(faces, eye).trace(a, b);
      for (final span in trace.spans) {
        expect(span.count, greaterThanOrEqualTo(0));
        for (final portion in [0.2, 0.5, 0.8]) {
          final t = span.start + (span.end - span.start) * portion;
          final point = a + (b - a) * t;
          expect(
            span.count,
            rayReference(point, faces, eye),
            reason: 'camera $view, target parameter $t',
          );
        }
      }
    }
  });
  test('Figure 6 external to internal contour adds one without reseeding', () {
    final visibility = QuantitativeVisibility(concaveL(), const V3(4, 3, -4));
    const outer = V3(2, 1, 1), corner = V3(1, 1, 1), inner = V3(1, -1, 1);
    expect(visibility.cornerOffset(outer, corner), 0);
    expect(visibility.cornerOffset(corner, inner), 1);
    final before = visibility.trace(outer, corner);
    expect(before.spans.last.count, 0);
    final after = visibility.trace(corner, inner);
    expect(after.reusedEndpoint, isTrue);
    expect(after.endpointCorrection, 1);
    expect(after.seed, 1);
  });

  test('Figure 6 internal contour to external subtracts one', () {
    final visibility = QuantitativeVisibility(concaveL(), const V3(4, 3, -4));
    const outer = V3(2, 1, 1), corner = V3(1, 1, 1), inner = V3(1, -1, 1);
    final before = visibility.trace(inner, corner);
    expect(before.spans.last.count, 1);
    final after = visibility.trace(corner, outer);
    expect(after.reusedEndpoint, isTrue);
    expect(after.endpointCorrection, -1);
    expect(after.seed, 0);
  });

  test('an internal noncontour corner has no Figure 6 offset', () {
    final visibility = QuantitativeVisibility(concaveL(), const V3(4, 3, 4));
    expect(visibility.cornerOffset(const V3(1, 1, 1), const V3(1, -1, 1)), 0);
  });
  test('world extension handles a target edge piercing a bounded face', () {
    final face = Face3([
      const V3(-1, -1, 4),
      const V3(1, -1, 4),
      const V3(1, 1, 4),
      const V3(-1, 1, 4),
    ], white);
    final spans = FaceIntervalVisibility([
      face,
    ], eye).trace(const V3(0, 0, 6), const V3(0, 0, 0));
    expect(spans.map((s) => s.count), [0, 1]);
    expect(spans[0].end, closeTo(1 / 3, 1e-6));
  });

  test(
    'world extension agrees with direct ray tests for intersecting boxes',
    () {
      final faces = [
        ...box(-0.3, 0, 4, 3, 2, 2),
        ...box(0.7, 0.2, 4.5, 2, 2, 2),
      ];
      final extension = FaceIntervalVisibility(faces, eye);
      for (final ends in [
        (a: const V3(-4, 0, 6), b: const V3(4, 0, 0)),
        (a: const V3(0, 0, 7), b: const V3(0, 0, 0)),
        (a: const V3(-5, 0, 0), b: const V3(5, 0, 0)),
      ]) {
        final spans = extension.trace(ends.a, ends.b);
        for (final span in spans) {
          final t = (span.start + span.end) / 2;
          expect(
            span.count,
            rayReference(ends.a + (ends.b - ends.a) * t, faces, eye),
          );
        }
      }
    },
  );
  test('connected concave surface boundaries match direct ray visibility', () {
    final faces = concaveL();
    for (final eye in [
      const V3(4, 3, -4),
      const V3(-3, 4, 5),
      const V3(5, -3, 4),
      const V3(4, 5, 4),
    ]) {
      final visibility = QuantitativeVisibility(faces, eye);
      for (final face in faces) {
        if (face.normal.dot(eye - face.vertices.first) <= 1e-7) continue;
        for (var i = 0; i < face.vertices.length; i++) {
          final a = face.vertices[i],
              b = face.vertices[(i + 1) % face.vertices.length];
          final trace = visibility.trace(a, b);
          for (final span in trace.spans) {
            final point = a + (b - a) * ((span.start + span.end) / 2);
            expect(
              span.count,
              rayReference(point, faces, eye),
              reason:
                  'connected edge ${a.x},${a.y},${a.z} to ${b.x},${b.y},${b.z}',
            );
          }
        }
      }
    }
  });
  test('shaded wall cannot cover an offset lower facade panel', () async {
    const camera = Camera3(V3(0, 5, 10), V3(0, 0, 0), focal: 250);
    const area = Rect.fromLTWH(0, 0, 400, 400);
    final wall = Face3(
      [
        const V3(-3, -2, 0),
        const V3(3, -2, 0),
        const V3(3, 5, 0),
        const V3(-3, 5, 0),
      ],
      const Color(0xff0000ff),
      unlit: true,
    );
    Face3 panel(double z, Color color) => Face3(
      [
        V3(-.75, -1.75, z),
        V3(.75, -1.75, z),
        V3(.75, -.25, z),
        V3(-.75, -.25, z),
      ],
      color,
      unlit: true,
    );
    for (final foreground in [false, true]) {
      final recorder = PictureRecorder();
      CanvasRenderer().draw(
        Canvas(recorder),
        area,
        [
          wall,
          panel(.05, const Color(0xffff0000)),
          if (foreground) panel(1, const Color(0xff00ff00)),
        ],
        camera,
        RenderMode.shaded,
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(400, 400);
      final bytes = await image.toByteData(format: ImageByteFormat.rawRgba);
      final sample = camera.project(V3(0, -1, foreground ? 1 : .05), area)!;
      final offset = (sample.dy.floor() * 400 + sample.dx.floor()) * 4;
      expect(bytes!.getUint8(offset), foreground ? 0 : 255);
      expect(bytes.getUint8(offset + 1), foreground ? 255 : 0);
      expect(bytes.getUint8(offset + 2), 0);
      image.dispose();
      picture.dispose();
    }
  });
}
