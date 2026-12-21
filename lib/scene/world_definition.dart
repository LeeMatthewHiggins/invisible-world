import 'dart:math' as math;
import '../geometry.dart';
import 'colliders.dart';

class WorldDefinition {
  static const islandSides = 20;
  static const islandRadius = 10.4;
  static const islandThickness = 1.4;
  static const islandCenterZ = 0.25;

  // One shared ring defines both the visible rim and the walkable boundary.
  static final List<V3> islandRim = List<V3>.unmodifiable(
    List.generate(islandSides, (i) {
      final angle = 2 * math.pi * i / islandSides;
      return V3(
        math.cos(angle) * islandRadius,
        0,
        math.sin(angle) * islandRadius + islandCenterZ,
      );
    }),
  );

  // The rendered explorer fits inside this upright collision cylinder.
  static const explorerRadius = .40;
  static const explorerMinY = .035;
  static const explorerHeight = 1.42;
  static const towerRadius = .78;
  static const towerHeight = 4.5;
  static const treeRadius = .78;
  static const treeHeight = 3.0;
  static const castleBody = Platform(-3.3, -4.65, 3.6, 3.2, 4.15);
  static const castleTowers = [
    V3(-5.95, 0, -6.75),
    V3(-.65, 0, -6.75),
    V3(-5.95, 0, -2.9),
    V3(-.65, 0, -2.9),
  ];
  static const trees = [V3(-8.1, 0, 3.5), V3(-7.6, 0, -6.0), V3(7.5, 0, 5.0)];
  // Full geometry envelopes also protect the player while airborne.
  static final sceneryPlatforms = [
    for (final p in castleTowers)
      Platform(p.x, p.z, 2 * towerRadius, 2 * towerRadius, towerHeight),
    for (final p in trees)
      Platform(p.x, p.z, 2 * treeRadius, 2 * treeRadius, treeHeight),
  ];
  static final platforms = [castleBody, ...sceneryPlatforms];
  static const pipes = [
    Pipe(3.2, -4.4, 1.15),
    Pipe(6.3, -4.6, 1.50),
    Pipe(8.0, -1.7, .90),
  ];
  static const coinPositions = [
    V3(0, .75, 3),
    V3(-1.8, .75, 2),
    V3(-4.5, .75, 3),
    V3(-3.5, .75, 6),
    V3(0, .75, 7),
    V3(4.5, .75, 5.5),
    V3(6.5, .75, 1.3),
    V3(3, .75, -1.7),
  ];
}
