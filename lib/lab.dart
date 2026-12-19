import 'dart:ui';
import 'geometry.dart';
import 'demo_selection.dart';

/// Closed, separated convex polyhedra: the controlled paper-validation scenes.
List<Face3> labScene(LabScene scene) {
  if (scene == LabScene.empty) return [];
  if (scene == LabScene.rotatingCube) {
    return boxFaces(
      const V3(0, 0, 1.5),
      const V3(2.4, 2.4, 2.4),
      const Color(0xff6edac6),
    );
  }
  final first = boxFaces(
    const V3(-.7, 0, 1.5),
    const V3(2.6, 2.4, 1),
    const Color(0xff6edac6),
  );
  if (scene == LabScene.singleSolid) return first;
  return [
    ...first,
    ...boxFaces(
      const V3(.55, 0, 4.5),
      const V3(2.1, 2.8, 1),
      const Color(0xffb6a2f5),
    ),
  ];
}

List<Face3> boxFaces(V3 c, V3 size, Color color) {
  final x = c.x,
      y = c.y,
      z = c.z,
      w = size.x / 2,
      h = size.y / 2,
      d = size.z / 2;
  final a = V3(x - w, y - h, z - d),
      b = V3(x + w, y - h, z - d),
      e = V3(x - w, y + h, z - d),
      f = V3(x + w, y + h, z - d);
  final g = V3(x - w, y - h, z + d),
      j = V3(x + w, y - h, z + d),
      k = V3(x - w, y + h, z + d),
      l = V3(x + w, y + h, z + d);
  return [
    Face3([a, e, f, b], color),
    Face3([g, j, l, k], color),
    Face3([a, g, k, e], color),
    Face3([b, f, l, j], color),
    Face3([e, k, l, f], color),
    Face3([a, b, j, g], color),
  ];
}

const probeStart = V3(-5, 0, -2);
const probeEnd = V3(5, 0, -2);
