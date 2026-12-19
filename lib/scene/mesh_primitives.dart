import 'dart:math' as math;
import 'dart:ui';
import '../geometry.dart';

Color colorTone(Color c, double f) => Color.fromARGB(
  (c.a * 255).round(),
  (c.r * f * 255).round().clamp(0, 255),
  (c.g * f * 255).round().clamp(0, 255),
  (c.b * f * 255).round().clamp(0, 255),
);

void appendFace(
  List<Face3> out,
  List<V3> vertices,
  Color color,
  V3 inside, {
  bool unlit = false,
  String tag = '',
}) {
  final normal = (vertices[1] - vertices[0]).cross(vertices[2] - vertices[0]);
  final center = vertices.reduce((a, b) => a + b) * (1 / vertices.length);
  out.add(
    Face3(
      normal.dot(center - inside) < 0 ? vertices.reversed.toList() : vertices,
      color,
      unlit: unlit,
      tag: tag,
    ),
  );
}

void appendBox(
  List<Face3> out,
  V3 c,
  double w,
  double h,
  double d,
  Color color, {
  bool unlit = false,
}) {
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
    appendFace(out, f.map((i) => v[i]).toList(), color, c, unlit: unlit);
  }
}

void appendDisc(
  List<Face3> out,
  V3 c,
  double radius,
  Color color,
  int sides, {
  bool unlit = false,
  String tag = '',
}) {
  final points = List.generate(sides, (i) {
    final a = -i * math.pi * 2 / sides;
    return c + V3(radius * math.cos(a), 0, radius * math.sin(a));
  });
  out.add(Face3(points, color, unlit: unlit, tag: tag));
}

void appendCylinder(
  List<Face3> out,
  V3 base,
  double radius,
  double h,
  Color color,
  int sides,
) {
  final bottom = List.generate(sides, (i) {
    final a = i * math.pi * 2 / sides;
    return base + V3(radius * math.cos(a), 0, radius * math.sin(a));
  });
  final top = bottom.map((p) => p + V3(0, h, 0)).toList();
  final inside = base + V3(0, h * 0.5, 0);
  appendFace(out, top, color, inside);
  for (var i = 0; i < sides; i++) {
    final j = (i + 1) % sides;
    appendFace(
      out,
      [bottom[i], bottom[j], top[j], top[i]],
      colorTone(color, 0.95 + (i % 3) * 0.025),
      inside,
    );
  }
}

void appendCone(
  List<Face3> out,
  V3 base,
  double radius,
  double h,
  Color color,
  int sides,
) {
  final apex = base + V3(0, h, 0);
  for (var i = 0; i < sides; i++) {
    final a = i * math.pi * 2 / sides, b = (i + 1) * math.pi * 2 / sides;
    appendFace(
      out,
      [
        base + V3(radius * math.cos(a), 0, radius * math.sin(a)),
        base + V3(radius * math.cos(b), 0, radius * math.sin(b)),
        apex,
      ],
      colorTone(color, 0.90 + (i % 4) * 0.05),
      base + V3(0, h * 0.3, 0),
    );
  }
}

void appendRoof(
  List<Face3> out,
  V3 base,
  double width,
  double depth,
  double height,
  Color color,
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
    appendFace(out, v, color, inside);
  }
}

void appendOctahedron(List<Face3> out, V3 c, double r, Color color) {
  final ring = [
    c + V3(r, 0, 0),
    c + V3(0, 0, r),
    c + V3(-r, 0, 0),
    c + V3(0, 0, -r),
  ];
  for (var i = 0; i < 4; i++) {
    final j = (i + 1) % 4;
    appendFace(out, [ring[i], ring[j], c + V3(0, r, 0)], color, c);
    appendFace(out, [ring[i], ring[j], c + V3(0, -r, 0)], color, c);
  }
}

void appendCoin(List<Face3> out, V3 center, double rotation) {
  final c = math.cos(rotation), s = math.sin(rotation);
  V3 transform(double x, double y, double z) =>
      center + V3(x * c + z * s, y, -x * s + z * c);
  final front = <V3>[], back = <V3>[];
  for (var i = 0; i < 8; i++) {
    final a = i * math.pi / 4;
    front.add(transform(math.cos(a) * 0.26, math.sin(a) * 0.31, 0.055));
    back.add(transform(math.cos(a) * 0.26, math.sin(a) * 0.31, -0.055));
  }
  appendFace(out, front, const Color(0xffffdc6d), center, unlit: true);
  appendFace(out, back, const Color(0xffffc145), center, unlit: true);
  for (var i = 0; i < 8; i++) {
    final j = (i + 1) % 8;
    appendFace(
      out,
      [front[i], front[j], back[j], back[i]],
      const Color(0xffdc9238),
      center,
      unlit: true,
    );
  }
  out.add(
    Face3(
      [
        transform(-0.035, -0.17, 0.057),
        transform(0.035, -0.17, 0.057),
        transform(0.035, 0.17, 0.057),
        transform(-0.035, 0.17, 0.057),
      ],
      const Color(0xfffff1ae),
      doubleSided: true,
      unlit: true,
    ),
  );
}

void appendStar(List<Face3> out, V3 center, double rotation, Color color) {
  final c = math.cos(rotation), s = math.sin(rotation);
  V3 transform(double x, double y, double z) =>
      center + V3(x * c + z * s, y, -x * s + z * c);
  final ring = List.generate(10, (i) {
    final a = math.pi / 2 + i * math.pi / 5;
    final r = i.isEven ? 0.65 : 0.31;
    return transform(math.cos(a) * r, math.sin(a) * r, 0);
  });
  for (var i = 0; i < 10; i++) {
    final j = (i + 1) % 10;
    appendFace(
      out,
      [ring[i], ring[j], transform(0, 0, 0.22)],
      i.isEven ? color : colorTone(color, 0.94),
      center,
      unlit: true,
    );
    appendFace(
      out,
      [ring[i], ring[j], transform(0, 0, -0.22)],
      colorTone(color, 0.87),
      center,
      unlit: true,
    );
  }
}
