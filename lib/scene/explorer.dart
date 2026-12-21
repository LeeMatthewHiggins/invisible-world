import 'dart:math' as math;
import '../geometry.dart';
import 'mesh_primitives.dart';
import 'world_definition.dart';

/// One closed humanoid extrusion. The gait changes its simple boundary rather
/// than overlapping separate limbs. Its entire yawed mesh stays within the
/// shared upright collision cylinder at every animation phase.
void appendExplorer(
  List<Face3> target, {
  required V3 player,
  required double facing,
  required double step,
  required double speed,
  required bool grounded,
}) {
  final swing = grounded ? math.sin(step) * math.min(1, speed / 3) : 0.0;
  final leftFoot = WorldDefinition.explorerMinY + math.max(0, -swing) * .06;
  final rightFoot = WorldDefinition.explorerMinY + math.max(0, swing) * .06;
  final outline = <(double, double)>[
    (-.22, leftFoot),
    (-.06, leftFoot),
    (-.06, .38),
    (.06, .38),
    (.06, rightFoot),
    (.22, rightFoot),
    (.22, .62),
    (.34, .55),
    (.37, .70),
    (.24, .98),
    (.15, .98),
    (.15, 1.05),
    (.23, 1.05),
    (.23, 1.30),
    (.29, 1.30),
    (.29, 1.38),
    (.20, WorldDefinition.explorerHeight),
    (-.20, WorldDefinition.explorerHeight),
    (-.29, 1.38),
    (-.29, 1.30),
    (-.23, 1.30),
    (-.23, 1.05),
    (-.15, 1.05),
    (-.15, .98),
    (-.24, .98),
    (-.37, .70),
    (-.34, .55),
    (-.22, .62),
  ];
  final transform = yawTransform(player, facing);
  appendExtrusion(
    target,
    [for (final p in outline) transform(p.$1, p.$2, .12)],
    [for (final p in outline) transform(p.$1, p.$2, -.12)],
    tag: 'explorer',
  );
}
