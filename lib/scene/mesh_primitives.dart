import 'dart:math' as math;
import '../geometry.dart';

void appendFace(
  List<Face3> out,
  List<V3> vertices,
  V3 inside, {
  String tag = '',
}) {
  final normal = (vertices[1] - vertices[0]).cross(vertices[2] - vertices[0]);
  final center = vertices.reduce((a, b) => a + b) * (1 / vertices.length);
  out.add(
    Face3(
      normal.dot(center - inside) < 0 ? vertices.reversed.toList() : vertices,
      tag: tag,
    ),
  );
}

/// Joins corresponding vertices of two rings in boundary order.
void appendRingWalls(
  List<Face3> out,
  List<V3> first,
  List<V3> second,
  V3 inside, {
  String tag = '',
}) {
  for (var i = 0; i < first.length; i++) {
    final j = (i + 1) % first.length;
    appendFace(
      out,
      [first[i], first[j], second[j], second[i]],
      inside,
      tag: tag,
    );
  }
}

/// Maps local coordinates into a translated, yaw-rotated mesh.
V3 Function(double, double, double) yawTransform(V3 center, double rotation) {
  final c = math.cos(rotation), s = math.sin(rotation);
  return (x, y, z) => center + V3(x * c + z * s, y, -x * s + z * c);
}

void appendBox(List<Face3> out, V3 c, double w, double h, double d) {
  final x = w / 2, y = h / 2, z = d / 2;
  final v = [
    c + V3(-x, -y, -z),
    c + V3(x, -y, -z),
    c + V3(x, -y, z),
    c + V3(-x, -y, z),
    c + V3(-x, y, -z),
    c + V3(x, y, -z),
    c + V3(x, y, z),
    c + V3(-x, y, z),
  ];
  for (final f in const [
    [0, 3, 2, 1],
    [4, 5, 6, 7],
    [0, 1, 5, 4],
    [1, 2, 6, 5],
    [2, 3, 7, 6],
    [3, 0, 4, 7],
  ]) {
    appendFace(out, f.map((i) => v[i]).toList(), c);
  }
}

void appendDisc(
  List<Face3> out,
  V3 c,
  double radius,
  int sides, {
  String tag = '',
}) {
  final points = List.generate(sides, (i) {
    final a = -i * math.pi * 2 / sides;
    return c + V3(radius * math.cos(a), 0, radius * math.sin(a));
  });
  out.add(Face3(points, tag: tag));
}

void appendCylinder(
  List<Face3> out,
  V3 base,
  double radius,
  double h,
  int sides,
) {
  final bottom = List.generate(sides, (i) {
    final a = i * math.pi * 2 / sides;
    return base + V3(radius * math.cos(a), 0, radius * math.sin(a));
  });
  final top = bottom.map((p) => p + V3(0, h, 0)).toList();
  final inside = base + V3(0, h * 0.5, 0);
  appendFace(out, top, inside);
  appendRingWalls(out, bottom, top, inside);
}

void appendCone(List<Face3> out, V3 base, double radius, double h, int sides) {
  final apex = base + V3(0, h, 0);
  for (var i = 0; i < sides; i++) {
    final a = i * math.pi * 2 / sides, b = (i + 1) * math.pi * 2 / sides;
    appendFace(out, [
      base + V3(radius * math.cos(a), 0, radius * math.sin(a)),
      base + V3(radius * math.cos(b), 0, radius * math.sin(b)),
      apex,
    ], base + V3(0, h * 0.3, 0));
  }
}

void appendRoof(
  List<Face3> out,
  V3 base,
  double width,
  double depth,
  double height,
) {
  final a = base + V3(-width / 2, 0, -depth / 2);
  final b = base + V3(width / 2, 0, -depth / 2);
  final c = base + V3(width / 2, 0, depth / 2);
  final d = base + V3(-width / 2, 0, depth / 2);
  final e = base + V3(-width * 0.28, height, 0);
  final f = base + V3(width * 0.28, height, 0);
  final inside = base + V3(0, 0.3, 0);
  for (final v in [
    [a, b, f, e],
    [b, c, f],
    [c, d, e, f],
    [d, a, e],
  ]) {
    appendFace(out, v, inside);
  }
}

void appendOctahedron(List<Face3> out, V3 c, double r) {
  final ring = [
    c + V3(r, 0, 0),
    c + V3(0, 0, r),
    c + V3(-r, 0, 0),
    c + V3(0, 0, -r),
  ];
  for (var i = 0; i < 4; i++) {
    final j = (i + 1) % 4;
    appendFace(out, [ring[i], ring[j], c + V3(0, r, 0)], c);
    appendFace(out, [ring[i], ring[j], c + V3(0, -r, 0)], c);
  }
}

void appendCoin(List<Face3> out, V3 center, double rotation) {
  final transform = yawTransform(center, rotation);
  final front = <V3>[], back = <V3>[];
  for (var i = 0; i < 8; i++) {
    final a = i * math.pi / 4;
    front.add(transform(math.cos(a) * 0.26, math.sin(a) * 0.31, 0.055));
    back.add(transform(math.cos(a) * 0.26, math.sin(a) * 0.31, -0.055));
  }
  appendFace(out, front, center);
  appendFace(out, back, center);
  appendRingWalls(out, front, back, center);
  out.add(
    Face3([
      transform(-0.035, -0.17, 0.057),
      transform(0.035, -0.17, 0.057),
      transform(0.035, 0.17, 0.057),
      transform(-0.035, 0.17, 0.057),
    ], doubleSided: true),
  );
}

void appendStar(List<Face3> out, V3 center, double rotation) {
  final transform = yawTransform(center, rotation);
  final ring = List.generate(10, (i) {
    final a = math.pi / 2 + i * math.pi / 5;
    final r = i.isEven ? 0.65 : 0.31;
    return transform(math.cos(a) * r, math.sin(a) * r, 0);
  });
  for (var i = 0; i < 10; i++) {
    final j = (i + 1) % 10;
    appendFace(out, [ring[i], ring[j], transform(0, 0, 0.22)], center);
    appendFace(out, [ring[i], ring[j], transform(0, 0, -0.22)], center);
  }
}
