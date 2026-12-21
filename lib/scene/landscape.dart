import 'dart:math' as math;
import '../geometry.dart';
import 'colliders.dart';
import 'world_definition.dart';
import 'mesh_primitives.dart';

/// Separate closed shells. Touching ground caps remain at y=0; no decorative
/// solid extends through the island or another scenery solid.
List<Face3> buildLandscape() {
  final faces = <Face3>[];
  _island(faces);
  _path(faces);
  _castle(faces);
  for (final pipe in WorldDefinition.pipes) {
    _pipe(faces, pipe);
  }
  for (final tree in WorldDefinition.trees) {
    appendRadialProfile(
      faces,
      tree,
      const [
        (y: 0, radius: .14),
        (y: .65, radius: .14),
        (y: .65, radius: WorldDefinition.treeRadius),
        (y: 1.2, radius: .58),
        (y: 1.2, radius: .70),
        (y: 1.95, radius: .38),
        (y: 1.95, radius: .50),
        (y: WorldDefinition.treeHeight, radius: .04),
      ],
      7,
      tag: 'tree',
    );
  }
  return List.unmodifiable(faces);
}

void _island(List<Face3> faces) {
  final top = WorldDefinition.islandRim;
  final bottom = [
    for (final p in top) V3(p.x, -WorldDefinition.islandThickness, p.z),
  ];
  const inside = V3(
    0,
    -WorldDefinition.islandThickness / 2,
    WorldDefinition.islandCenterZ,
  );
  appendFace(faces, top, inside, tag: 'terrain');
  appendFace(faces, bottom, inside, tag: 'island');
  appendRingWalls(faces, top, bottom, inside, tag: 'island');
}

void _path(List<Face3> faces) {
  const top = [
    V3(-.85, .018, 6.2),
    V3(.85, .018, 6.2),
    V3(-2.45, .018, -1.85),
    V3(-4.15, .018, -1.85),
  ];
  final bottom = [for (final p in top) V3(p.x, 0, p.z)];
  const inside = V3(-1.65, .009, 2.175);
  appendFace(faces, top, inside, tag: 'path');
  appendFace(faces, bottom, inside, tag: 'path');
  appendRingWalls(faces, top, bottom, inside, tag: 'path');
}

List<V3> _rectangle(double y, double width, double depth) {
  final body = WorldDefinition.castleBody;
  return [
    V3(body.x - width / 2, y, body.z - depth / 2),
    V3(body.x + width / 2, y, body.z - depth / 2),
    V3(body.x + width / 2, y, body.z + depth / 2),
    V3(body.x - width / 2, y, body.z + depth / 2),
  ];
}

void _castle(List<Face3> faces) {
  // Wall, eaves and roof share rings instead of intersecting separate boxes.
  appendLoft(faces, [
    _rectangle(0, 3.4, 3.0),
    _rectangle(2.95, 3.4, 3.0),
    _rectangle(
      3.05,
      WorldDefinition.castleBody.width,
      WorldDefinition.castleBody.depth,
    ),
    _rectangle(WorldDefinition.castleBody.top, 2.6, .08),
  ], tag: 'castle');
  for (final tower in WorldDefinition.castleTowers) {
    appendRadialProfile(
      faces,
      tower,
      const [
        (y: 0, radius: .62),
        (y: 2.8, radius: .62),
        (y: 2.8, radius: .70),
        (y: 3.1, radius: .70),
        (y: 3.1, radius: WorldDefinition.towerRadius),
        (y: WorldDefinition.towerHeight, radius: .06),
      ],
      8,
      tag: 'castle-tower',
    );
  }
}

void _pipe(List<Face3> faces, Pipe pipe) {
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
  final floor = ring(Pipe.innerRadius, Pipe.floorHeight);
  void face(List<V3> vertices) => faces.add(Face3(vertices, tag: 'pipe'));
  // The cavity is part of the one closed cup boundary; no hidden cylinder
  // or cap is left inside it.
  for (var i = 0; i < Pipe.sides; i++) {
    final j = (i + 1) % Pipe.sides;
    face([base[i], shoulder[i], shoulder[j], base[j]]);
    face([shoulder[i], rim[i], rim[j], shoulder[j]]);
    face([rim[i], inner[i], inner[j], rim[j]]);
    face([floor[i], floor[j], inner[j], inner[i]]);
  }
  face(base);
  face(floor.reversed.toList());
}
