import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:invisible_world/geometry.dart';
import 'package:invisible_world/material_geometry.dart';
import 'package:invisible_world/scene/explorer.dart';
import 'package:invisible_world/scene/landscape.dart';
import 'package:invisible_world/scene/mesh_primitives.dart';
import 'package:invisible_world/scene/world_definition.dart';

void expectClosedMaterial(List<Face3> faces, String context) {
  final audit = auditMaterialGeometry(faces);
  expect(audit.issues, isEmpty, reason: '$context: ${audit.issues.join('; ')}');
  expect(faces.every((face) => !face.doubleSided), isTrue, reason: context);
}

void main() {
  test('a stepped radial loft is one closed outward nonpiercing shell', () {
    final faces = <Face3>[];
    appendRadialProfile(faces, const V3(0, 0, 0), const [
      (y: 0, radius: .2),
      (y: .5, radius: .2),
      (y: .5, radius: 1),
      (y: 1.5, radius: .05),
    ], 8);
    expectClosedMaterial(faces, 'stepped profile');
    expect(faces, hasLength(26));
  });

  test('coin and star remain closed through every sampled yaw', () {
    for (var i = 0; i < 12; i++) {
      final coin = <Face3>[], star = <Face3>[];
      appendCoin(coin, const V3(0, 1, 0), i * math.pi / 6);
      appendStar(star, const V3(0, 1, 0), i * math.pi / 6);
      expectClosedMaterial(coin, 'coin yaw $i');
      expectClosedMaterial(star, 'star yaw $i');
    }
  });

  test(
    'the animated explorer is one closed mesh inside its collision envelope',
    () {
      for (var yaw = 0; yaw < 8; yaw++) {
        for (var phase = 0; phase < 8; phase++) {
          final faces = <Face3>[];
          appendExplorer(
            faces,
            player: const V3(0, 0, 0),
            facing: yaw * math.pi / 4,
            step: phase * math.pi / 4,
            speed: 6.3,
            grounded: true,
          );
          expectClosedMaterial(faces, 'explorer yaw $yaw, phase $phase');
          for (final p in faces.expand((face) => face.vertices)) {
            expect(
              math.sqrt(p.x * p.x + p.z * p.z),
              lessThanOrEqualTo(WorldDefinition.explorerRadius),
            );
            expect(
              p.y,
              inInclusiveRange(
                WorldDefinition.explorerMinY,
                WorldDefinition.explorerHeight,
              ),
            );
          }
        }
      }
    },
  );

  test(
    'the complete static playground is closed and has no face piercings',
    () {
      final faces = buildLandscape();
      expectClosedMaterial(faces, 'static playground');
      final tags = faces.map((face) => face.tag).toSet();
      expect(
        tags,
        containsAll([
          'terrain',
          'island',
          'path',
          'castle',
          'castle-tower',
          'tree',
          'pipe',
        ]),
      );
    },
  );

  test('the path is one closed slab above the ground plane', () {
    final path = buildLandscape().where((face) => face.tag == 'path').toList();
    expect(path, hasLength(6));
    expect(path.where((face) => face.normal.y > .99), hasLength(1));
    for (final p in path.expand((face) => face.vertices)) {
      expect(p.y, inInclusiveRange(0, .018));
      expect(p.y, lessThan(WorldDefinition.explorerMinY));
    }
  });

  test(
    'all tower, tree and castle vertices fit the shared collision envelopes',
    () {
      for (final face in buildLandscape()) {
        final envelopes = switch (face.tag) {
          'castle' => [WorldDefinition.castleBody],
          'castle-tower' || 'tree' => WorldDefinition.sceneryPlatforms,
          _ => null,
        };
        if (envelopes == null) continue;
        expect(
          envelopes.any(
            (envelope) => face.vertices.every(
              (p) =>
                  envelope.contains(p.x, p.z, 1e-12) &&
                  p.y >= envelope.bottom &&
                  p.y <= envelope.top,
            ),
          ),
          isTrue,
          reason: '${face.tag} must fit a full-height collision envelope',
        );
      }
    },
  );
}
