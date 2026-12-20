import 'dart:math' as math;
import '../geometry.dart';
import 'colliders.dart';
import 'world_definition.dart';
import 'mesh_primitives.dart';

List<Face3> buildLandscape() => _LandscapeBuilder().build();

class _LandscapeBuilder {
  final _landscape = <Face3>[];
  final _islandRim = WorldDefinition.islandRim;
  final pipes = WorldDefinition.pipes;
  static const islandThickness = WorldDefinition.islandThickness;
  static const islandCenterZ = WorldDefinition.islandCenterZ;
  static const islandSides = WorldDefinition.islandSides;
  List<Face3> build() {
    _buildLandscape();
    return List.unmodifiable(_landscape);
  }

  void _buildLandscape() {
    final bottom = [for (final p in _islandRim) V3(p.x, -islandThickness, p.z)];
    const inside = V3(0, -islandThickness / 2, islandCenterZ);
    // A closed prism: one planar grass face, one bottom, and twenty walls.
    appendFace(_landscape, _islandRim, inside, tag: 'terrain');
    appendFace(_landscape, bottom, inside, tag: 'island');
    for (var i = 0; i < islandSides; i++) {
      final j = (i + 1) % islandSides;
      appendFace(
        _landscape,
        [_islandRim[i], _islandRim[j], bottom[j], bottom[i]],
        inside,
        tag: 'island',
      );
    }

    // Pond and shoreline boundaries, clear of the main course.
    appendDisc(_landscape, const V3(-6.9, 0.015, -0.0), 2.0, 16);
    appendDisc(_landscape, const V3(-6.9, 0.03, -0.0), 1.72, 16);
    appendDisc(_landscape, const V3(-6.9, 0.04, -0.15), 1.19, 12);
    for (var i = 0; i < 3; i++) {
      appendBox(
        _landscape,
        V3(-7.3 + i * 0.5, 0.052, -0.9 + i * 0.48),
        0.7,
        0.008,
        0.05,
      );
    }

    // One uninterrupted convex top face from spawn to the castle steps.
    // The closed slab extends into the soil rather than floating as a sheet.
    const pathTop = [
      V3(-0.85, 0.018, 6.2),
      V3(0.85, 0.018, 6.2),
      V3(-2.45, 0.018, -1.85),
      V3(-4.15, 0.018, -1.85),
    ];
    final pathBottom = [for (final p in pathTop) V3(p.x, -0.12, p.z)];
    const pathInside = V3(-1.65, -0.051, 2.175);
    appendFace(_landscape, pathTop, pathInside, tag: 'path');
    appendFace(_landscape, pathBottom, pathInside, tag: 'path');
    for (var i = 0; i < pathTop.length; i++) {
      final j = (i + 1) % pathTop.length;
      appendFace(
        _landscape,
        [pathTop[i], pathTop[j], pathBottom[j], pathBottom[i]],
        pathInside,
        tag: 'path',
      );
    }
    _castle();
    for (final pipe in pipes) {
      _pipe(pipe);
    }
    _tree(-8.1, 3.5, 1.0);
    _tree(-7.6, -6.0, 1.1);
    _tree(7.5, 5.0, 1.0);
    for (final p in const [V3(-8.7, 0, 1.9), V3(2.3, 0, 7.7)]) {
      _bush(p, 0.55);
    }
    // Small stone markers flank the entry path.
    for (final x in [-1.0, 1.0]) {
      appendBox(_landscape, V3(x, 0.24, 7.8), 0.5, 0.48, 0.5);
      appendCone(_landscape, V3(x, 0.48, 7.8), 0.38, 0.45, 4);
    }
  }

  void _pipe(Pipe pipe) {
    List<V3> ring(double radius, double y) => List.generate(Pipe.sides, (i) {
      final angle = i * 2 * math.pi / Pipe.sides;
      return V3(
        pipe.x + radius * math.cos(angle),
        y,
        pipe.z + radius * math.sin(angle),
      );
    });
    final base = ring(Pipe.bodyRadius, 0);
    final shoulder = ring(Pipe.bodyRadius, pipe.top - Pipe.rimHeight);
    final rim = ring(Pipe.rimRadius, pipe.top);
    final inner = ring(Pipe.innerRadius, pipe.top);
    final cavityFloor = ring(Pipe.innerRadius, Pipe.floorHeight);
    void face(List<V3> vertices) {
      _landscape.add(Face3(vertices, tag: 'pipe'));
    }

    // These explicitly wound quads make a closed, concave cup solid. The
    // mouth and cavity are modeled by their actual surface boundaries.
    for (var i = 0; i < Pipe.sides; i++) {
      final j = (i + 1) % Pipe.sides;
      face([base[i], shoulder[i], shoulder[j], base[j]]);
      face([shoulder[i], rim[i], rim[j], shoulder[j]]);
      face([rim[i], inner[i], inner[j], rim[j]]);
      face([cavityFloor[i], cavityFloor[j], inner[j], inner[i]]);
    }
    face(base);
    face(cavityFloor.reversed.toList());
  }

  void _castle() {
    final body = WorldDefinition.castleBody;
    appendBox(
      _landscape,
      V3(body.x, (body.top + body.bottom) / 2, body.z),
      body.width,
      body.top - body.bottom,
      body.depth,
    );
    appendBox(_landscape, const V3(-3.3, 0.23, -4.65), 4.5, 0.46, 3.7);
    appendBox(_landscape, const V3(-3.3, 3.0, -4.65), 4.4, 0.24, 3.6);
    appendRoof(_landscape, const V3(-3.3, 3.1, -4.65), 4.6, 3.8, 1.25);
    appendBox(_landscape, const V3(-3.3, 5.0, -4.65), 0.065, 1.6, 0.065);
    for (final x in [-5.55, -1.05]) {
      for (final z in [-6.25, -2.95]) {
        appendCylinder(_landscape, V3(x, 0, z), 0.73, 3.45, 8);
        appendCylinder(_landscape, V3(x, 3.16, z), 0.87, 0.34, 8);
        appendCone(_landscape, V3(x, 3.5, z), 1.02, 1.52, 8);
        appendCylinder(_landscape, V3(x, 4.92, z), 0.07, 0.32, 6);
        appendBox(_landscape, V3(x, 2.45, z + 0.733), 0.25, 0.62, 0.012);
        appendBox(_landscape, V3(x, 2.42, z + 0.748), 0.035, 0.61, 0.012);
      }
    }
    // Arched wooden door on the facade, assembled as a short polygon.
    _landscape.add(
      Face3(const [
        V3(-3.91, 0.02, -2.991),
        V3(-2.69, 0.02, -2.991),
        V3(-2.69, 1.18, -2.991),
        V3(-2.86, 1.50, -2.991),
        V3(-3.30, 1.67, -2.991),
        V3(-3.74, 1.50, -2.991),
        V3(-3.91, 1.18, -2.991),
      ], doubleSided: true),
    );
    appendBox(_landscape, const V3(-3.3, 0.67, -2.97), 0.035, 1.34, 0.018);
    appendBox(_landscape, const V3(-3.13, 0.75, -2.94), 0.075, 0.075, 0.04);
    for (final x in [-4.3, -2.3]) {
      appendBox(_landscape, V3(x, 2.20, -2.99), 0.48, 0.70, 0.018);
      appendBox(_landscape, V3(x, 2.20, -2.969), 0.045, 0.70, 0.018);
      appendBox(_landscape, V3(x, 2.20, -2.952), 0.48, 0.045, 0.018);
      appendBox(_landscape, V3(x, 1.82, -2.94), 0.60, 0.10, 0.18);
    }
    appendBox(_landscape, const V3(-3.3, 0.07, -2.55), 1.75, 0.14, 0.85);
    appendBox(_landscape, const V3(-3.3, 0.025, -1.98), 2.0, 0.05, 0.4);
    // A circular rose window on the roof-facing gable.
    appendBox(_landscape, const V3(-3.3, 3.15, -2.65), 0.92, 0.68, 0.12);
  }

  void _tree(double x, double z, double scale) {
    appendCylinder(_landscape, V3(x, 0, z), 0.14 * scale, 0.9 * scale, 5);
    appendCone(
      _landscape,
      V3(x, 0.55 * scale, z),
      0.90 * scale,
      1.65 * scale,
      7,
    );
    appendCone(
      _landscape,
      V3(x, 1.15 * scale, z),
      0.69 * scale,
      1.55 * scale,
      7,
    );
    appendCone(
      _landscape,
      V3(x, 1.85 * scale, z),
      0.46 * scale,
      1.15 * scale,
      7,
    );
  }

  void _bush(V3 p, double radius) {
    appendOctahedron(_landscape, p + V3(0, radius * 0.65, 0), radius);
    appendOctahedron(
      _landscape,
      p + V3(radius * 0.6, radius * 0.45, 0.05),
      radius * 0.7,
    );
  }
}
