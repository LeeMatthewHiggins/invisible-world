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

/// Joins corresponding vertices of two rings of a convex prism.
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

/// Closed loft through counterclockwise X/Z rings, ordered bottom to top.
/// Explicit winding also handles horizontal shoulders and concave profiles;
/// there are no internal caps between adjoining rings.
void appendLoft(List<Face3> out, List<List<V3>> rings, {String tag = ''}) {
  assert(rings.length >= 2);
  assert(rings.every((ring) => ring.length == rings.first.length));
  out.add(Face3(rings.first, tag: tag));
  for (var level = 1; level < rings.length; level++) {
    final lower = rings[level - 1], upper = rings[level];
    for (var i = 0; i < lower.length; i++) {
      final j = (i + 1) % lower.length;
      out.add(Face3([lower[i], upper[i], upper[j], lower[j]], tag: tag));
    }
  }
  out.add(Face3(rings.last.reversed.toList(), tag: tag));
}

List<V3> radialRing(V3 center, double radius, int sides) => [
  for (var i = 0; i < sides; i++)
    center +
        V3(
          radius * math.cos(i * 2 * math.pi / sides),
          0,
          radius * math.sin(i * 2 * math.pi / sides),
        ),
];

void appendRadialProfile(
  List<Face3> out,
  V3 base,
  List<({double y, double radius})> profile,
  int sides, {
  String tag = '',
}) => appendLoft(out, [
  for (final level in profile)
    radialRing(base + V3(0, level.y, 0), level.radius, sides),
], tag: tag);

/// Maps local coordinates into a translated, yaw-rotated mesh.
V3 Function(double, double, double) yawTransform(V3 center, double rotation) {
  final c = math.cos(rotation), s = math.sin(rotation);
  return (x, y, z) => center + V3(x * c + z * s, y, -x * s + z * c);
}

/// A closed extrusion of a simple counterclockwise X/Y boundary.
void appendExtrusion(
  List<Face3> out,
  List<V3> front,
  List<V3> back, {
  String tag = '',
}) {
  out.add(Face3(front, tag: tag));
  out.add(Face3(back.reversed.toList(), tag: tag));
  for (var i = 0; i < front.length; i++) {
    final j = (i + 1) % front.length;
    out.add(Face3([front[i], back[i], back[j], front[j]], tag: tag));
  }
}

void appendCoin(List<Face3> out, V3 center, double rotation) {
  final transform = yawTransform(center, rotation);
  final front = <V3>[], back = <V3>[];
  for (var i = 0; i < 8; i++) {
    final a = i * math.pi / 4;
    front.add(transform(math.cos(a) * .26, math.sin(a) * .31, .055));
    back.add(transform(math.cos(a) * .26, math.sin(a) * .31, -.055));
  }
  appendExtrusion(out, front, back, tag: 'coin');
}

void appendStar(List<Face3> out, V3 center, double rotation) {
  final transform = yawTransform(center, rotation);
  final ring = List.generate(10, (i) {
    final a = math.pi / 2 + i * math.pi / 5;
    final r = i.isEven ? .65 : .31;
    return transform(math.cos(a) * r, math.sin(a) * r, 0);
  });
  for (var i = 0; i < 10; i++) {
    final j = (i + 1) % 10;
    appendFace(
      out,
      [ring[i], ring[j], transform(0, 0, .22)],
      center,
      tag: 'goal',
    );
    appendFace(
      out,
      [ring[i], ring[j], transform(0, 0, -.22)],
      center,
      tag: 'goal',
    );
  }
}
