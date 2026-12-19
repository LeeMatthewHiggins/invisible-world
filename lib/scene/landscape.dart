import 'dart:math' as math;
import 'dart:ui';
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
    const grass = Color(0xff77c96b);
    const cliff = Color(0xffe3b684);
    const stone = Color(0xffc7d9d4);
    final bottom = [for (final p in _islandRim) V3(p.x, -islandThickness, p.z)];
    const inside = V3(0, -islandThickness / 2, islandCenterZ);
    // A closed prism: one planar grass face, one bottom, and twenty walls.
    appendFace(_landscape, _islandRim, grass, inside, tag: 'terrain');
    appendFace(
      _landscape,
      bottom,
      const Color(0xffb49170),
      inside,
      tag: 'island',
    );
    for (var i = 0; i < islandSides; i++) {
      final j = (i + 1) % islandSides;
      appendFace(
        _landscape,
        [_islandRim[i], _islandRim[j], bottom[j], bottom[i]],
        cliff,
        inside,
        tag: 'island',
      );
    }

    // Shallow sapphire pond and cream shoreline, clear of the main course.
    appendDisc(
      _landscape,
      const V3(-6.9, 0.015, -0.0),
      2.0,
      const Color(0xffe8d8a4),
      16,
    );
    appendDisc(
      _landscape,
      const V3(-6.9, 0.03, -0.0),
      1.72,
      const Color(0xff4bb7d1),
      16,
      unlit: true,
    );
    appendDisc(
      _landscape,
      const V3(-6.9, 0.04, -0.15),
      1.19,
      const Color(0xff61cddd),
      12,
      unlit: true,
    );
    for (var i = 0; i < 3; i++) {
      appendBox(
        _landscape,
        V3(-7.3 + i * 0.5, 0.052, -0.9 + i * 0.48),
        0.7,
        0.008,
        0.05,
        const Color(0xffb0efed),
        unlit: true,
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
    const pathColor = Color(0xffdcca97);
    appendFace(_landscape, pathTop, pathColor, pathInside, tag: 'path');
    appendFace(_landscape, pathBottom, pathColor, pathInside, tag: 'path');
    for (var i = 0; i < pathTop.length; i++) {
      final j = (i + 1) % pathTop.length;
      appendFace(
        _landscape,
        [pathTop[i], pathTop[j], pathBottom[j], pathBottom[i]],
        pathColor,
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
      appendBox(_landscape, V3(x, 0.24, 7.8), 0.5, 0.48, 0.5, stone);
      appendCone(
        _landscape,
        V3(x, 0.48, 7.8),
        0.38,
        0.45,
        const Color(0xfff0d7ab),
        4,
      );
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
    void face(List<V3> vertices, Color color) {
      _landscape.add(Face3(vertices, color, tag: 'pipe'));
    }

    // These explicitly wound quads make a closed, concave cup solid. The
    // mouth is actual empty space, not a dark disc painted over a cylinder.
    for (var i = 0; i < Pipe.sides; i++) {
      final j = (i + 1) % Pipe.sides;
      face([
        base[i],
        shoulder[i],
        shoulder[j],
        base[j],
      ], const Color(0xff36a86b));
      face([shoulder[i], rim[i], rim[j], shoulder[j]], const Color(0xff45bd79));
      face([rim[i], inner[i], inner[j], rim[j]], const Color(0xff76db96));
      face([
        cavityFloor[i],
        cavityFloor[j],
        inner[j],
        inner[i],
      ], const Color(0xff24684d));
    }
    face(base, const Color(0xff29774f));
    face(cavityFloor.reversed.toList(), const Color(0xff286b4e));
  }

  void _castle() {
    const ivory = Color(0xfff4e3bf);
    const roof = Color(0xffef785d);
    const roofDark = Color(0xffc95249);
    const trim = Color(0xffffefce);
    final body = WorldDefinition.castleBody;
    appendBox(
      _landscape,
      V3(body.x, (body.top + body.bottom) / 2, body.z),
      body.width,
      body.top - body.bottom,
      body.depth,
      ivory,
    );
    appendBox(
      _landscape,
      const V3(-3.3, 0.23, -4.65),
      4.5,
      0.46,
      3.7,
      const Color(0xffd3c8ae),
    );
    appendBox(_landscape, const V3(-3.3, 3.0, -4.65), 4.4, 0.24, 3.6, trim);
    appendRoof(_landscape, const V3(-3.3, 3.1, -4.65), 4.6, 3.8, 1.25, roof);
    appendBox(
      _landscape,
      const V3(-3.3, 5.0, -4.65),
      0.065,
      1.6,
      0.065,
      const Color(0xff725847),
    );
    for (final x in [-5.55, -1.05]) {
      for (final z in [-6.25, -2.95]) {
        appendCylinder(_landscape, V3(x, 0, z), 0.73, 3.45, ivory, 8);
        appendCylinder(_landscape, V3(x, 3.16, z), 0.87, 0.34, trim, 8);
        appendCone(_landscape, V3(x, 3.5, z), 1.02, 1.52, roof, 8);
        appendCylinder(
          _landscape,
          V3(x, 4.92, z),
          0.07,
          0.32,
          const Color(0xffffd578),
          6,
        );
        appendBox(
          _landscape,
          V3(x, 2.45, z + 0.733),
          0.25,
          0.62,
          0.012,
          const Color(0xff537582),
        );
        appendBox(_landscape, V3(x, 2.42, z + 0.748), 0.035, 0.61, 0.012, trim);
      }
    }
    // Arched wooden door on the facade, assembled as a short polygon.
    _landscape.add(
      Face3(
        const [
          V3(-3.91, 0.02, -2.991),
          V3(-2.69, 0.02, -2.991),
          V3(-2.69, 1.18, -2.991),
          V3(-2.86, 1.50, -2.991),
          V3(-3.30, 1.67, -2.991),
          V3(-3.74, 1.50, -2.991),
          V3(-3.91, 1.18, -2.991),
        ],
        const Color(0xff795448),
        doubleSided: true,
      ),
    );
    appendBox(
      _landscape,
      const V3(-3.3, 0.67, -2.97),
      0.035,
      1.34,
      0.018,
      const Color(0xff503e38),
    );
    appendBox(
      _landscape,
      const V3(-3.13, 0.75, -2.94),
      0.075,
      0.075,
      0.04,
      const Color(0xffffd172),
    );
    for (final x in [-4.3, -2.3]) {
      appendBox(
        _landscape,
        V3(x, 2.20, -2.99),
        0.48,
        0.70,
        0.018,
        const Color(0xff638e97),
      );
      appendBox(_landscape, V3(x, 2.20, -2.969), 0.045, 0.70, 0.018, trim);
      appendBox(_landscape, V3(x, 2.20, -2.952), 0.48, 0.045, 0.018, trim);
      appendBox(_landscape, V3(x, 1.82, -2.94), 0.60, 0.10, 0.18, trim);
    }
    appendBox(
      _landscape,
      const V3(-3.3, 0.07, -2.55),
      1.75,
      0.14,
      0.85,
      const Color(0xffe3d6b8),
    );
    appendBox(
      _landscape,
      const V3(-3.3, 0.025, -1.98),
      2.0,
      0.05,
      0.4,
      const Color(0xffe3d6b8),
    );
    // A circular rose window on the roof-facing gable.
    appendBox(
      _landscape,
      const V3(-3.3, 3.15, -2.65),
      0.92,
      0.68,
      0.12,
      roofDark,
    );
  }

  void _tree(double x, double z, double scale) {
    appendCylinder(
      _landscape,
      V3(x, 0, z),
      0.14 * scale,
      0.9 * scale,
      const Color(0xff97704f),
      5,
    );
    appendCone(
      _landscape,
      V3(x, 0.55 * scale, z),
      0.90 * scale,
      1.65 * scale,
      const Color(0xff398a64),
      7,
    );
    appendCone(
      _landscape,
      V3(x, 1.15 * scale, z),
      0.69 * scale,
      1.55 * scale,
      const Color(0xff4aab74),
      7,
    );
    appendCone(
      _landscape,
      V3(x, 1.85 * scale, z),
      0.46 * scale,
      1.15 * scale,
      const Color(0xff6dc586),
      7,
    );
  }

  void _bush(V3 p, double radius) {
    appendOctahedron(
      _landscape,
      p + V3(0, radius * 0.65, 0),
      radius,
      const Color(0xff4ba96e),
    );
    appendOctahedron(
      _landscape,
      p + V3(radius * 0.6, radius * 0.45, 0.05),
      radius * 0.7,
      const Color(0xff6fc782),
    );
  }
}
