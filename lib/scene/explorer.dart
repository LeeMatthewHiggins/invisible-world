import 'dart:math' as math;
import '../geometry.dart';
import 'mesh_primitives.dart';

void appendExplorer(
  List<Face3> target, {
  required V3 player,
  required double facing,
  required double step,
  required double speed,
  required bool grounded,
}) {
  final local = <Face3>[];
  final swing = grounded ? math.sin(step) * math.min(1, speed / 3) : 0.65;
  appendBox(local, V3(-0.16, 0.13, swing * 0.11 + 0.06), 0.24, 0.24, 0.38);
  appendBox(local, V3(0.16, 0.13, -swing * 0.11 + 0.06), 0.24, 0.24, 0.38);
  appendBox(local, V3(-0.15, 0.36, swing * 0.09), 0.21, 0.32, 0.24);
  appendBox(local, V3(0.15, 0.36, -swing * 0.09), 0.21, 0.32, 0.24);
  appendBox(local, const V3(0, 0.69, 0), 0.53, 0.48, 0.32);
  appendBox(local, const V3(0, 0.53, 0.03), 0.46, 0.25, 0.34);
  appendBox(local, const V3(-0.15, 0.73, 0.176), 0.08, 0.27, 0.026);
  appendBox(local, const V3(0.15, 0.73, 0.176), 0.08, 0.27, 0.026);
  appendBox(
    local,
    V3(-0.37, 0.61 + swing * 0.06, -swing * 0.12),
    0.19,
    0.35,
    0.23,
  );
  appendBox(
    local,
    V3(0.37, 0.61 - swing * 0.06, swing * 0.12),
    0.19,
    0.35,
    0.23,
  );
  appendBox(
    local,
    V3(-0.37, 0.43 + swing * 0.06, -swing * 0.12),
    0.20,
    0.19,
    0.24,
  );
  appendBox(
    local,
    V3(0.37, 0.43 - swing * 0.06, swing * 0.12),
    0.20,
    0.19,
    0.24,
  );
  appendBox(local, const V3(0, 1.03, 0.01), 0.43, 0.38, 0.39);
  appendBox(local, const V3(0, 1.13, -0.16), 0.45, 0.25, 0.12);
  appendBox(local, const V3(0, 1.23, 0.01), 0.50, 0.15, 0.44);
  appendBox(local, const V3(0, 1.19, 0.23), 0.43, 0.06, 0.22);
  appendBox(local, const V3(0, 1.01, 0.235), 0.13, 0.12, 0.13);
  for (final x in [-0.12, 0.12]) {
    appendBox(local, V3(x, 1.09, 0.212), 0.052, 0.075, 0.015);
  }
  final c = math.cos(facing), s = math.sin(facing);
  for (final face in local) {
    target.add(
      Face3(
        face.vertices
            .map((v) => player + V3(v.x * c + v.z * s, v.y, -v.x * s + v.z * c))
            .toList(),
        tag: 'explorer',
      ),
    );
  }
}
