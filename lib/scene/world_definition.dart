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

  static const castleBody = Platform(-3.3, -4.65, 4.1, 3.3, 3.0);
  static const platforms = [castleBody];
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
