import 'dart:math' as math;
import 'dart:ui';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:invisible_world/geometry.dart';
import 'package:invisible_world/renderer.dart';
import 'package:invisible_world/shading/face_order.dart';
import 'package:invisible_world/world.dart';

// Independent oracle: intersect a camera ray with the original face planes,
// test parity in each face's own 2D plane, and choose the nearest hit. This
// does not use BSP splits, traversal, or the QI solver.
class _RayFace {
  final Face3 face;
  late final V3 normal = face.normal;
  late final V3 origin = face.vertices.first;
  late final V3 u = (face.vertices[1] - origin).normalized;
  late final V3 v = normal.cross(u);
  late final rings = [
    for (final ring in face.boundaries)
      [for (final p in ring) Offset((p - origin).dot(u), (p - origin).dot(v))],
  ];
  _RayFace(this.face);
  double? hit(V3 eye, V3 ray) {
    final denominator = normal.dot(ray);
    if (denominator.abs() < 1e-12) return null;
    final t = normal.dot(origin - eye) / denominator;
    if (t < .2) return null;
    final p = eye + ray * t - origin;
    final x = p.dot(u), y = p.dot(v);
    var inside = false;
    for (final ring in rings) {
      var a = ring.last;
      for (final b in ring) {
        if ((a.dy > y) != (b.dy > y) &&
            x < a.dx + (y - a.dy) * (b.dx - a.dx) / (b.dy - a.dy)) {
          inside = !inside;
        }
        a = b;
      }
    }
    return inside ? t : null;
  }
}

Future<ByteData> _render(
  List<Face3> faces,
  Camera3 camera,
  Rect viewport,
  CanvasRenderer renderer,
) async {
  final recorder = PictureRecorder();
  renderer.draw(Canvas(recorder), viewport, faces, camera, RenderMode.shaded);
  final picture = recorder.endRecording();
  final image = await picture.toImage(
    viewport.width.toInt(),
    viewport.height.toInt(),
  );
  final bytes = (await image.toByteData(format: ImageByteFormat.rawRgba))!;
  image.dispose();
  picture.dispose();
  return bytes;
}

Future<int> _checkPixels(
  List<Face3> originals,
  Camera3 camera, {
  int stride = 11,
  CanvasRenderer? renderer,
  Map<Face3, Face3>? palette,
}) async {
  palette ??= {};
  const viewport = Rect.fromLTWH(0, 0, 384, 320);
  // Distinct flat colours identify the surface that actually won the paint.
  final faces = [
    for (var i = 0; i < originals.length; i++)
      palette.putIfAbsent(
        originals[i],
        () => Face3(
          originals[i].vertices,
          Color(0xff000000 | ((i + 1) * 7919 & 0xffffff)),
          holes: originals[i].holes,
          doubleSided: originals[i].doubleSided,
          unlit: true,
        ),
      ),
  ];
  final candidates = [
    for (final face in faces)
      if (face.doubleSided ||
          face.normal.dot(camera.position - face.vertices.first) > 1e-7)
        _RayFace(face),
  ];
  final forward = camera.forward, right = camera.right, up = camera.up;
  Face3? nearest(double x, double y) {
    final ray =
        forward +
        right * ((x - viewport.center.dx) / camera.focal) -
        up * ((y - viewport.center.dy) / camera.focal);
    var depth = double.infinity;
    Face3? result;
    for (final candidate in candidates) {
      final t = candidate.hit(camera.position, ray);
      if (t != null && t < depth - 1e-8) {
        depth = t;
        result = candidate.face;
      }
    }
    return result;
  }

  final pixels = await _render(
    faces,
    camera,
    viewport,
    renderer ?? CanvasRenderer(),
  );
  var checked = 0;
  for (var y = 7; y < 313; y += stride) {
    for (var x = 7; x < 377; x += stride) {
      final face = nearest(x + .5, y + .5);
      if (face == null) continue;
      // Keep anti-aliasing, silhouettes and exact intersection ties out of
      // colour assertions. All five rays must hit the same original face.
      if (![
        (-1.5, 0.0),
        (1.5, 0.0),
        (0.0, -1.5),
        (0.0, 1.5),
      ].every((d) => identical(nearest(x + .5 + d.$1, y + .5 + d.$2), face))) {
        continue;
      }
      final offset = (y * 384 + x) * 4;
      final actual =
          (pixels.getUint8(offset) << 16) |
          (pixels.getUint8(offset + 1) << 8) |
          pixels.getUint8(offset + 2);
      expect(
        actual,
        face.color.toARGB32() & 0xffffff,
        reason:
            'pixel ($x,$y), eye (${camera.position.x},${camera.position.y},${camera.position.z})',
      );
      checked++;
    }
  }
  return checked;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final crossing = [
    Face3(
      const [V3(-2, -2, -1), V3(2, -2, 1), V3(2, 2, 1), V3(-2, 2, -1)],
      const Color(0xffff0000),
      doubleSided: true,
    ),
    Face3(
      const [V3(-2, -2, 1), V3(2, -2, -1), V3(2, 2, -1), V3(-2, 2, 1)],
      const Color(0xff0000ff),
      doubleSided: true,
    ),
  ];
  test('crossing sheets are split without changing their source topology', () {
    final ordered = orderShadedFaces(crossing, const V3(0, 0, 10));
    expect(ordered.length, greaterThan(crossing.length));
    expect(crossing.map((f) => f.vertices.length), [4, 4]);
    for (final fragment in ordered) {
      expect(crossing.contains(fragment.source), isTrue);
      for (final loop in fragment.loops) {
        for (final p in loop) {
          expect(
            fragment.source.normal
                .dot(p - fragment.source.vertices.first)
                .abs(),
            lessThan(1e-12),
          );
        }
      }
    }
  });
  test(
    'intersecting faces paint the nearest surface from both sides',
    () async {
      var checked = 0;
      for (final eye in [
        const V3(0, 0, 8),
        const V3(2, 1, 8),
        const V3(0, 0, -8),
      ]) {
        checked += await _checkPixels(
          crossing,
          Camera3(eye, const V3(0, 0, 0), focal: 300),
          stride: 7,
        );
      }
      expect(checked, greaterThan(1000));
    },
  );
  test('splitting a concave face and a hole retains empty regions', () async {
    final faces = [
      Face3(
        const [
          V3(-3, -3, 0),
          V3(3, -3, 0),
          V3(3, 3, 0),
          V3(1, 3, 0),
          V3(1, 1, 0),
          V3(-1, 1, 0),
          V3(-1, 3, 0),
          V3(-3, 3, 0),
        ],
        const Color(0xffffffff),
        holes: const [
          [V3(-.6, -2, 0), V3(-.6, -.5, 0), V3(.6, -.5, 0), V3(.6, -2, 0)],
        ],
        doubleSided: true,
      ),
      ...crossing,
    ];
    for (final eye in [const V3(1, 1, 9), const V3(-2, -1, -9)]) {
      expect(
        await _checkPixels(
          faces,
          Camera3(eye, const V3(0, 0, 0), focal: 300),
          stride: 7,
        ),
        greaterThan(500),
      );
    }
  });
  test('split faces remain correct across the camera near plane', () async {
    expect(
      await _checkPixels(
        crossing,
        const Camera3(V3(.5, 0, .25), V3(0, 0, 0), focal: 160),
      ),
      greaterThan(100),
    );
  });
  test('close parallel sheets retain their actual depth order', () async {
    final faces = [
      for (final z in [4e-7, 0.0])
        Face3(
          [V3(-2, -2, z), V3(2, -2, z), V3(2, 2, z), V3(-2, 2, z)],
          const Color(0xffffffff),
          doubleSided: true,
        ),
    ];
    for (final z in [8.0, -8.0]) {
      expect(
        await _checkPixels(faces, Camera3(V3(0, 0, z), const V3(0, 0, 0))),
        greaterThan(100),
      );
    }
  });
  test('cached static partitions accept moving and removed geometry', () async {
    final world = World();
    final renderer = CanvasRenderer();
    final palette = <Face3, Face3>{};
    var checked = 0;
    for (var i = 0; i < 12; i++) {
      world.update(.05, 1, -1, jump: i < 3);
      if (i == 6) world.coins.first.collected = true;
      checked += await _checkPixels(
        world.faces.where((f) => f.tag != 'shadow').toList(),
        Camera3(V3(9 + i * .02, 10, 17), const V3(0, 1, 0), focal: 320),
        renderer: renderer,
        palette: palette,
      );
    }
    expect(checked, greaterThan(2000));
  });
  test(
    'castle camera sweep matches independent nearest-surface pixels',
    () async {
      final faces = World().faces.where((f) => f.tag != 'shadow').toList();
      const target = V3(-3.3, 2, -4.65);
      final renderer = CanvasRenderer();
      final palette = <Face3, Face3>{};
      var checked = 0;
      for (final pitch in [.15, .6]) {
        for (var i = 0; i < 24; i++) {
          final yaw = i * math.pi / 12 + .031;
          final eye =
              target +
              V3(
                math.sin(yaw) * math.cos(pitch) * 14,
                math.sin(pitch) * 14,
                math.cos(yaw) * math.cos(pitch) * 14,
              );
          checked += await _checkPixels(
            faces,
            Camera3(eye, target, focal: 320),
            renderer: renderer,
            palette: palette,
          );
        }
      }
      expect(checked, greaterThan(8000));
      // ignore: avoid_print
      print(
        'Shaded castle sweep: 48 views, $checked nearest-surface pixel checks.',
      );
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
