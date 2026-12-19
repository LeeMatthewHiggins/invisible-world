import 'dart:math' as math;
import 'dart:ui';

import 'package:invisible_world/geometry.dart';

/// The exact repaired 90-face island preceding the simplified playground.
/// Keep its geometry independent of World so the original underside flicker
/// and five-face corner regressions survive changes to the playable artwork.
List<Face3> legacyIslandFixture() {
  final faces = <Face3>[];
  const grass = Color(0xff77c96b);
  const cliff = Color(0xffe3b684);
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
  // the front/back adjacency needed for contour classification. Ground
  // painter layering is handled by the presentation code, not by changing
  // the solid's topology.
  for (var i = 0; i < count; i++) {
    final a = border[i], b = border[(i + 1) % count];
    final lowA = V3(a.x * 0.89, -2.4 - (i % 3) * 0.22, a.z * 0.89);
    final lowB = V3(b.x * 0.89, -2.4 - ((i + 1) % 3) * 0.22, b.z * 0.89);
    _face(
      faces,
      [const V3(0, 0, 0), b, a],
      _tone(grass, [1.0, 0.98, 1.035, 1.01][i % 4]),
      middle,
      tag: 'terrain',
    );
    _face(
      faces,
      [a, b, V3(b.x, -0.24, b.z), V3(a.x, -0.24, a.z)],
      const Color(0xff4b9b62),
      middle,
      tag: 'island',
    );
    // These four points are generally noncoplanar: the lower rim changes
    // both height and inset. Represent its two actual planar facets instead
    // of assigning the entire warped quad the first triangle's plane.
    _face(
      faces,
      [V3(a.x, -0.24, a.z), V3(b.x, -0.24, b.z), lowB],
      _tone(cliff, 0.9 + (i % 4) * 0.045),
      middle,
      tag: 'island',
    );
    _face(
      faces,
      [V3(a.x, -0.24, a.z), lowB, lowA],
      _tone(cliff, 0.9 + (i % 4) * 0.045),
      middle,
      tag: 'island',
    );
    _face(
      faces,
      [lowA, lowB, const V3(0.5, -5.0, 0)],
      _tone(const Color(0xff9e876a), 0.85 + (i % 3) * 0.1),
      middle,
      tag: 'island',
    );
  }

  return faces;
}

Color _tone(Color c, double f) => Color.fromARGB(
  (c.a * 255).round(),
  (c.r * f * 255).round().clamp(0, 255),
  (c.g * f * 255).round().clamp(0, 255),
  (c.b * f * 255).round().clamp(0, 255),
);

void _face(
  List<Face3> out,
  List<V3> vertices,
  Color color,
  V3 inside, {
  String tag = '',
}) {
  final normal = (vertices[1] - vertices[0]).cross(vertices[2] - vertices[0]);
  final center = vertices.reduce((a, b) => a + b) * (1 / vertices.length);
  out.add(
    Face3(
      normal.dot(center - inside) < 0 ? vertices.reversed.toList() : vertices,
      color,
      tag: tag,
    ),
  );
}
