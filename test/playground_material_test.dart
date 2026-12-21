import 'package:flutter_test/flutter_test.dart';
import 'package:invisible_world/geometry.dart';
import 'package:invisible_world/material_geometry.dart';
import 'package:invisible_world/world.dart';

import 'world_test.dart' show dt, step, walkTo;

class _SceneAudit {
  final World world;
  final int interval;
  int frames = 0, checks = 0;
  _SceneAudit(this.world, {this.interval = 12});

  void observe() {
    frames++;
    if (frames % interval == 0) check();
  }

  void check() {
    final result = auditMaterialGeometry(world.faces);
    expect(
      result.isValid,
      isTrue,
      reason:
          'frame $frames, feet (${world.player.x}, ${world.player.y}, '
          '${world.player.z}): ${result.issues.take(6).join('; ')}',
    );
    checks++;
  }
}

void main() {
  test(
    'the complete coin route and goal retain valid original material edges',
    () {
      final world = World();
      // Use one stateful controller/audit pair throughout collection transitions.
      final route = _SceneAudit(world);
      route.check();
      for (final coin in world.coins) {
        walkTo(world, coin.position.x, coin.position.z, observe: route.observe);
        route.check();
      }
      expect(world.goalVisible, isTrue);
      walkTo(world, world.goal.x, world.goal.z, observe: route.observe);
      expect(world.won, isTrue);
      expect(world.goalVisible, isFalse);
      route.check();
      expect(route.checks, greaterThan(40));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'all three pipe jumps and cavity descents stay nonpiercing',
    () {
      for (var index = 0; index < 3; index++) {
        final world = World();
        final audit = _SceneAudit(world, interval: 4);
        final pipe = world.pipes[index];
        walkTo(world, pipe.x, pipe.z + 1.6, observe: audit.observe);
        var landed = false;
        for (var i = 0; i < 240; i++) {
          final dz = pipe.z + .65 - world.player.z;
          world.update(dt, 0, dz.abs() > .06 ? dz.sign : 0, jump: i == 0);
          audit.observe();
          if (i > 12 && world.grounded) {
            landed = true;
            break;
          }
        }
        expect(landed, isTrue, reason: 'pipe $index');
        expect(world.player.y, closeTo(pipe.top, 1e-9));
        audit.check();
        walkTo(world, pipe.x, pipe.z, tolerance: .02, observe: audit.observe);
        step(world, 180, observe: audit.observe);
        expect(world.player.y, closeTo(Pipe.floorHeight, 1e-9));
        audit.check();
        expect(audit.checks, greaterThan(40));
      }
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'jumping and sliding beside every scenery footprint preserves geometry',
    () {
      for (var index = 0; index < World().platforms.length; index++) {
        final world = World();
        final obstacle = world.platforms[index];
        world.player = V3(
          obstacle.x,
          0,
          obstacle.z + obstacle.depth / 2 + World.playerRadius + .06,
        );
        final audit = _SceneAudit(world, interval: 8);
        audit.check();
        for (var frame = 0; frame < 144; frame++) {
          world.update(
            1 / 60,
            .35,
            -1,
            jump: frame == 0 || frame == 72,
            sprint: true,
          );
          audit.observe();
        }
        audit.check();
      }
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'falling and attempted island-side reentry preserve the whole body',
    () {
      final world = World();
      final audit = _SceneAudit(world, interval: 4);
      walkTo(world, 9, World.islandCenterZ, observe: audit.observe);
      var fell = false;
      for (var frame = 0; frame < 240; frame++) {
        world.update(1 / 60, 1, 0, sprint: true);
        audit.observe();
        if (world.player.y < -.5) {
          fell = true;
          break;
        }
      }
      expect(fell, isTrue);
      for (var frame = 0; frame < 20; frame++) {
        world.update(1 / 60, -1, 0, sprint: true);
        audit.observe();
      }
      var respawned = false;
      for (var frame = 0; frame < 180; frame++) {
        world.update(1 / 60, 0, 0);
        audit.observe();
        if (world.grounded && world.player.y == 0 && world.player.z == 5) {
          respawned = true;
          break;
        }
      }
      expect(respawned, isTrue);
      audit.check();
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
