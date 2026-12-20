import 'dart:math' as math;

import 'package:invisible_world/geometry.dart';

/// The exact repaired 90-face island preceding the simplified playground.
/// Keep its geometry independent of World so the original underside flicker
/// and five-face corner regressions survive changes to the playable artwork.
List<Face3> legacyIslandFixture() {
  final faces = <Face3>[];
  final border = <V3>[];
  const count = 18;
  for (var i = 0; i < count; i++) {
    final a = 2 * math.pi * i / count;
    final r = 1 + 0.028 * math.sin(i * 3.7);
    border.add(V3(math.cos(a) * 10.8 * r, 0, math.sin(a) * 9.4 * r + 0.25));
  }
  final middle = const V3(0, -1.6, 0);
  // The top and the walls use the same boundary vertices. The old clipped
  // grass grid introduced T-junctions at the unsplit wall edges, which lost
  // the front/back adjacency needed for contour classification.
  for (var i = 0; i < count; i++) {
    final a = border[i], b = border[(i + 1) % count];
    final lowA = V3(a.x * 0.89, -2.4 - (i % 3) * 0.22, a.z * 0.89);
    final lowB = V3(b.x * 0.89, -2.4 - ((i + 1) % 3) * 0.22, b.z * 0.89);
    _face(faces, [const V3(0, 0, 0), b, a], middle, tag: 'terrain');
    _face(
      faces,
      [a, b, V3(b.x, -0.24, b.z), V3(a.x, -0.24, a.z)],
      middle,
      tag: 'island',
    );
    // These four points are generally noncoplanar: the lower rim changes
    // both height and inset. Represent its two actual planar facets instead
    // of assigning the entire warped quad the first triangle's plane.
    _face(
      faces,
      [V3(a.x, -0.24, a.z), V3(b.x, -0.24, b.z), lowB],
      middle,
      tag: 'island',
    );
    _face(faces, [V3(a.x, -0.24, a.z), lowB, lowA], middle, tag: 'island');
    _face(faces, [lowA, lowB, const V3(0.5, -5.0, 0)], middle, tag: 'island');
  }

  return faces;
}

void _face(List<Face3> out, List<V3> vertices, V3 inside, {String tag = ''}) {
  final normal = (vertices[1] - vertices[0]).cross(vertices[2] - vertices[0]);
  final center = vertices.reduce((a, b) => a + b) * (1 / vertices.length);
  out.add(
    Face3(
      normal.dot(center - inside) < 0 ? vertices.reversed.toList() : vertices,
      tag: tag,
    ),
  );
}
