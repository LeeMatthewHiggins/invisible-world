import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:invisible_world/geometry.dart';
import 'package:invisible_world/main.dart';
import 'package:invisible_world/world.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('paused ticks do not repaint but camera input still does', () {
    final model = DemoModel()..inspectUnderside();
    addTearDown(model.dispose);
    var repaints = 0;
    model.addListener(() => repaints++);
    final mesh = model.world.faces;
    final initialYaw = model.yaw;
    for (var i = 0; i < 240; i++) {
      model.tick(1 / 60);
    }
    expect(repaints, 0);
    expect(model.time, 0);
    expect(model.world.time, 0);
    expect(identical(model.world.faces, mesh), isTrue);

    model.down(const Offset(100, 200), 1);
    model.move(const Offset(120, 210), 1);
    model.up(const Offset(120, 210), 1);
    expect(repaints, greaterThan(0));
    expect(model.yaw, lessThan(initialYaw));
    expect(model.paused, isTrue);
    expect(identical(model.world.faces, mesh), isTrue);
  });

  test('hover repaints only when the highlighted control changes', () {
    final model = DemoModel()..paused = true;
    addTearDown(model.dispose);
    model.hits.add(Hit(const Rect.fromLTWH(100, 100, 50, 30), () {}, 'test'));
    var repaints = 0;
    model.addListener(() => repaints++);
    model.setHover(const Offset(20, 20));
    expect(repaints, 0);
    model.setHover(const Offset(110, 110));
    expect(repaints, 1);
    model.setHover(const Offset(120, 110));
    expect(repaints, 1);
    model.setHover(const Offset(200, 200));
    expect(repaints, 2);
    model.tick(1 / 60);
    expect(repaints, 2);
  });

  test('FPS uses real elapsed time while simulation retains its time cap', () {
    final model = DemoModel();
    addTearDown(model.dispose);
    for (var i = 0; i < 300; i++) {
      model.tick(.2);
    }
    expect(model.fps, closeTo(5, .001));
    expect(model.time, closeTo(15, 1e-10));
    expect(model.world.time, closeTo(15, 1e-10));
  });

  test('world snapshots are reusable and cannot be mutated by a caller', () {
    final world = World();
    final first = world.faces;
    expect(identical(first, world.faces), isTrue);
    world.player = V3(world.player.x, world.player.y, world.player.z);
    expect(identical(first, world.faces), isTrue);
    // A locked goal is absent, so changing only won leaves this mesh unchanged.
    world.won = true;
    expect(identical(first, world.faces), isTrue);
    expect(() => first.clear(), throwsUnsupportedError);
    expect(world.faces, isNotEmpty);
  });

  test('unlocking and collecting the goal updates the cached mesh', () {
    final world = World();
    expect(world.faces.where((face) => face.tag == 'goal'), isEmpty);
    for (final coin in world.coins) {
      coin.collected = true;
    }
    final unlocked = world.faces;
    expect(unlocked.where((face) => face.tag == 'goal'), isNotEmpty);
    world.won = true;
    expect(identical(unlocked, world.faces), isFalse);
    expect(world.faces.where((face) => face.tag == 'goal'), isEmpty);
  });

  test(
    'every externally mutable mesh input invalidates a world snapshot',
    () {
      final world = World();
      var previous = world.faces;
      final changes = <void Function()>[
        () => world.time += .01,
        () => world.player = world.player + const V3(.1, .2, .3),
        () => world.facing += .2,
        () => world.grounded = false,
        () => world.coins.first.collected = true,
        () => world.coins[1] = Coin(const V3(2, 1, 2)),
        () => world.coins.add(Coin(const V3(3, 1, 3))),
        () => world.reset(),
      ];
      for (final change in changes) {
        change();
        final next = world.faces;
        expect(identical(next, previous), isFalse);
        expect(identical(next, world.faces), isTrue);
        previous = next;
      }
      world.update(1 / 60, 1, 0);
      expect(identical(previous, world.faces), isFalse);
    },
  );
}
