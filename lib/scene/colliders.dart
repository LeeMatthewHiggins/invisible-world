import 'dart:math' as math;

class Platform {
  final double x, z, width, depth, top;
  final double bottom;
  final bool solid;
  const Platform(
    this.x,
    this.z,
    this.width,
    this.depth,
    this.top, {
    this.bottom = 0,
    this.solid = true,
  });

  bool contains(double px, double pz, [double margin = 0]) =>
      (px - x).abs() <= width / 2 + margin &&
      (pz - z).abs() <= depth / 2 + margin;
}

/// A low-sided hollow pipe. The collision footprint uses the same octagonal
/// cross-section as the mesh, including the open mouth and walkable rim.
class Pipe {
  static const sides = 8;
  static const bodyRadius = .72;
  static const rimRadius = .84;
  static const innerRadius = .48;
  static const rimHeight = .24;
  static const floorHeight = .08;
  static final _normals = List.generate(sides, (i) {
    final angle = (i + .5) * 2 * math.pi / sides;
    return (math.cos(angle), math.sin(angle));
  });
  static final _apothemFactor = math.cos(math.pi / sides);

  final double x, z, top;
  const Pipe(this.x, this.z, this.top);

  bool _contains(double px, double pz, double radius, double margin) {
    final limit = radius * _apothemFactor + margin;
    for (final (nx, nz) in _normals) {
      if ((px - x) * nx + (pz - z) * nz > limit) return false;
    }
    return true;
  }

  bool insideMouth(double px, double pz, [double margin = 0]) =>
      _contains(px, pz, innerRadius, margin);

  bool supportsRim(double px, double pz, [double margin = .12]) =>
      _contains(px, pz, rimRadius, margin) && !insideMouth(px, pz, -margin);

  bool blocks(
    double px,
    double pz,
    double feet, [
    double margin = .40,
    double height = 1.42,
  ]) {
    if (feet >= top || feet + height <= 0) return false;
    final highestContact = math.min(top, feet + height);
    final flare = ((highestContact - (top - rimHeight)) / rimHeight).clamp(
      0.0,
      1.0,
    );
    final radius = bodyRadius + (rimRadius - bodyRadius) * flare;
    return _contains(px, pz, radius, margin) && !insideMouth(px, pz, -margin);
  }
}
