import 'dart:math' as math;
import 'dart:ui';

class V3 {
  final double x, y, z;
  const V3(this.x, this.y, this.z);
  V3 operator +(V3 b) => V3(x + b.x, y + b.y, z + b.z);
  V3 operator -(V3 b) => V3(x - b.x, y - b.y, z - b.z);
  V3 operator *(double k) => V3(x * k, y * k, z * k);
  double dot(V3 b) => x * b.x + y * b.y + z * b.z;
  V3 cross(V3 b) => V3(y * b.z - z * b.y, z * b.x - x * b.z, x * b.y - y * b.x);
  double get length => math.sqrt(dot(this));
  V3 get normalized {
    final magnitude = length;
    return magnitude == 0 ? const V3(0, 0, 0) : this * (1 / magnitude);
  }
}

class Face3 {
  final List<V3> vertices;
  final List<List<V3>> holes;
  final bool doubleSided;
  final String tag;
  Face3(
    List<V3> vertices, {
    this.doubleSided = false,
    this.tag = '',
    List<List<V3>> holes = const [],
  }) : vertices = List<V3>.unmodifiable(vertices),
       holes = List<List<V3>>.unmodifiable(
         holes.map((loop) => List<V3>.unmodifiable(loop)),
       );

  // Geometry is immutable, including callers' original lists. Derived values
  // can therefore be reused without stale normals or validation results.
  late final List<List<V3>> boundaries = List<List<V3>>.unmodifiable([
    vertices,
    ...holes,
  ]);
  late final V3 normal = _normal();
  late final V3 center =
      vertices.reduce((a, b) => a + b) * (1 / vertices.length);

  V3 _normal() {
    for (var i = 1; i + 1 < vertices.length; i++) {
      final n = (vertices[i] - vertices[0]).cross(
        vertices[i + 1] - vertices[0],
      );
      if (n.length > 0) return n.normalized;
    }
    return const V3(0, 0, 0);
  }
}

class Camera3 {
  final V3 position, target;
  final double focal;
  const Camera3(this.position, this.target, {this.focal = 700});

  factory Camera3.orbit({
    required V3 target,
    required double yaw,
    required double pitch,
    required double radius,
    double focal = 700,
  }) => Camera3(
    target +
        V3(
          math.sin(yaw) * math.cos(pitch) * radius,
          math.sin(pitch) * radius,
          math.cos(yaw) * math.cos(pitch) * radius,
        ),
    target,
    focal: focal,
  );

  V3 get forward => (target - position).normalized;
  V3 get right => forward.cross(const V3(0, 1, 0)).normalized;
  V3 get up => right.cross(forward).normalized;
  V3 view(V3 p) {
    final d = p - position;
    return V3(d.dot(right), d.dot(up), d.dot(forward));
  }

  Offset? project(V3 p, Rect viewport) {
    final v = view(p);
    if (v.z < 0.2) return null;
    return Offset(
      viewport.center.dx + v.x * focal / v.z,
      viewport.center.dy - v.y * focal / v.z,
    );
  }
}

enum RenderMode { hiddenLine, qi, wireframe }

class RenderStats {
  final int faces, edges, visible, hidden;
  const RenderStats({
    this.faces = 0,
    this.edges = 0,
    this.visible = 0,
    this.hidden = 0,
  });
}
