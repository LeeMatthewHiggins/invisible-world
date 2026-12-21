import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:invisible_world/world.dart';
import 'package:invisible_world/geometry.dart';

const double dt = 1 / 120;

void step(
  World world,
  int frames, {
  double x = 0,
  double z = 0,
  bool jump = false,
  void Function()? observe,
}) {
  for (var i = 0; i < frames; i++) {
    world.update(dt, x, z, jump: jump);
    observe?.call();
  }
}

/// A position-feedback controller uses only the same direction/jump inputs as
/// a player. It never writes to the player's position or collectible state.
void walkTo(
  World world,
  double x,
  double z, {
  double tolerance = 0.12,
  void Function()? observe,
}) {
  for (var i = 0; i < 1200; i++) {
    final dx = x - world.player.x, dz = z - world.player.z;
    final distance = math.sqrt(dx * dx + dz * dz);
    if (distance < tolerance) return;
    world.update(dt, dx / distance, dz / distance);
    observe?.call();
  }
  fail(
    'Could not walk to ($x, $z), stopped at '
    '(${world.player.x}, ${world.player.y}, ${world.player.z})',
  );
}

void _expectClosedPipeShell(List<Face3> faces) {
  (double, double, double) key(V3 point) => (point.x, point.y, point.z);
  final edges =
      <((double, double, double), (double, double, double)), List<(V3, V3)>>{};
  for (final face in faces) {
    for (var i = 0; i < face.vertices.length; i++) {
      final a = face.vertices[i],
          b = face.vertices[(i + 1) % face.vertices.length];
      final forward = (key(a), key(b)), reverse = (key(b), key(a));
      final existing = edges[forward] ?? edges[reverse];
      if (existing == null) {
        edges[forward] = [(a, b)];
      } else {
        existing.add((a, b));
      }
    }
  }
  expect(edges, isNotEmpty);
  for (final incident in edges.values) {
    expect(
      incident,
      hasLength(2),
      reason: 'Each wall edge must close another face',
    );
    expect(key(incident.first.$1), key(incident.last.$2));
    expect(key(incident.first.$2), key(incident.last.$1));
  }
}

void main() {
  test(
    'gravity preserves ground and a jump returns to its starting surface',
    () {
      final world = World();
      step(world, 240);
      expect(world.grounded, isTrue);
      expect(world.player.y, 0);
      world.update(dt, 0, 0, jump: true);
      expect(world.grounded, isFalse);
      double peak = world.player.y;
      for (var i = 0; i < 120; i++) {
        world.update(dt, 0, 0);
        peak = math.max(peak, world.player.y);
      }
      expect(peak, greaterThan(1.7));
      expect(peak, lessThan(1.9));
      expect(world.player.y, 0);
      expect(world.grounded, isTrue);
    },
  );

  test('holding jump does not repeatedly trigger jumps after landing', () {
    final world = World();
    step(world, 240, jump: true);
    expect(world.player.y, 0);
    expect(world.grounded, isTrue);
    world.update(dt, 0, 0, jump: false);
    world.update(dt, 0, 0, jump: true);
    expect(world.player.y, greaterThan(0));
  });

  test('walking off the island falls and respawns without losing coins', () {
    final world = World();
    walkTo(world, 0, 3);
    expect(world.collectedCoins, 1);
    bool fell = false;
    bool respawned = false;
    for (var i = 0; i < 1200; i++) {
      world.update(dt, 0, 1);
      if (world.player.y < -2) fell = true;
      if (fell && world.player.y == 0 && world.player.z == 5) {
        respawned = true;
        break;
      }
    }
    expect(fell, isTrue);
    expect(respawned, isTrue);
    expect(world.collectedCoins, greaterThanOrEqualTo(1));
    expect(world.grounded, isTrue);
  });

  test(
    'the full ground route and courtyard star are reachable without jumping',
    () {
      final world = World();
      for (final coin in world.coins) {
        walkTo(world, coin.position.x, coin.position.z);
        expect(world.player.y, 0);
        expect(world.grounded, isTrue);
      }
      expect(world.collectedCoins, world.totalCoins);
      expect(world.collectedCoins, world.coinsRequired);
      expect(world.won, isFalse);
      expect(world.faces.any((face) => face.tag == 'goal'), isTrue);
      walkTo(world, world.goal.x, world.goal.z);
      expect(world.won, isTrue);
      expect(world.faces.any((face) => face.tag == 'goal'), isFalse);
      expect(world.player.y, 0);
    },
  );

  test('a clear ground-level route remains through the right meadow', () {
    final world = World();
    for (final point in const [
      (4.0, 2.4),
      (6.6, 0.7),
      (5.4, -1.7),
      (1.0, -1.7),
    ]) {
      walkTo(world, point.$1, point.$2);
      expect(world.player.y, 0);
      expect(world.grounded, isTrue);
    }
  });

  test('pipe meshes are closed shells with genuinely open mouths', () {
    final world = World();
    final faces = world.faces.where((face) => face.tag == 'pipe').toList();
    _expectClosedPipeShell(faces);
    for (final pipe in world.pipes) {
      // An independent vertical ray through the center must hit only the
      // cavity floor and the underside, never a face across the mouth.
      final hits = <double>[];
      for (final face in faces) {
        final n = face.normal, origin = face.vertices.first;
        if (n.y.abs() < 1e-10) continue;
        final y =
            origin.y -
            (n.x * (pipe.x - origin.x) + n.z * (pipe.z - origin.z)) / n.y;
        final point = V3(pipe.x, y, pipe.z);
        var inside = true;
        for (var i = 0; i < face.vertices.length; i++) {
          final a = face.vertices[i],
              b = face.vertices[(i + 1) % face.vertices.length];
          if ((b - a).cross(point - a).dot(n) < -1e-9) inside = false;
        }
        if (inside) hits.add(y);
      }
      hits.sort();
      expect(hits, hasLength(2));
      expect(hits[0], closeTo(0, 1e-9));
      expect(hits[1], closeTo(Pipe.floorHeight, 1e-9));
    }
  });

  test('pipe walls block walking without blocking the coin route', () {
    final world = World();
    final pipe = world.pipes.first;
    walkTo(world, pipe.x, pipe.z + 1.6);
    step(world, 240, z: -1);
    expect(world.player.y, 0);
    expect(world.player.z, greaterThan(pipe.z + Pipe.bodyRadius));
    expect(world.player.z, lessThan(pipe.z + Pipe.rimRadius + .5));
    expect(
      pipe.blocks(
        world.player.x,
        world.player.z,
        world.player.y,
        World.playerRadius,
        World.playerHeight,
      ),
      isFalse,
    );
  });

  test('jumping lands on a pipe rim and its mouth remains physically open', () {
    final world = World();
    final pipe = world.pipes.first;
    walkTo(world, pipe.x, pipe.z + 1.6);
    var landed = false;
    final targetZ = pipe.z + .65;
    for (var i = 0; i < 240; i++) {
      final dz = targetZ - world.player.z;
      world.update(dt, 0, dz.abs() > .06 ? dz.sign : 0, jump: i == 0);
      if (i > 12 && world.grounded) {
        landed = true;
        break;
      }
    }
    expect(landed, isTrue);
    expect(world.player.y, closeTo(pipe.top, 1e-9));
    walkTo(world, pipe.x, pipe.z, tolerance: .04);
    step(world, 180);
    expect(world.player.y, closeTo(Pipe.floorHeight, 1e-9));
    expect(world.grounded, isTrue);
    expect(world.won, isFalse);
  });

  test('the castle wall still blocks walking', () {
    final world = World();
    walkTo(world, -3.3, -1.5);
    step(world, 180, z: -1);
    expect(world.player.y, 0);
    final wall = world.platforms.first;
    final contact = wall.z + wall.depth / 2 + World.playerRadius;
    expect(world.player.z, greaterThanOrEqualTo(contact));
    expect(world.player.z, lessThan(contact + .05));
  });

  test('ground supports the finite body until it clears the polygon chord', () {
    final world = World();
    final rim = world.faces
        .singleWhere((face) => face.tag == 'terrain')
        .vertices;
    // Use a rim segment on the open east side, away from castle collision.
    final index = rim.indexWhere((point) => point.x == World.islandRadius);
    final a = rim[index], b = rim[(index + 1) % rim.length];
    final middle = (a + b) * .5;
    final outward = V3(middle.x, 0, middle.z - World.islandCenterZ).normalized;
    world.player = middle - outward * .01;
    step(world, 30);
    expect(world.grounded, isTrue);
    expect(world.player.y, 0);
    world.player = middle + outward * (World.playerRadius - .01);
    step(world, 30);
    expect(world.grounded, isTrue);
    expect(world.player.y, 0);
    world.player = middle + outward * (World.playerRadius + .01);
    step(world, 30);
    expect(world.grounded, isFalse);
    expect(world.player.y, lessThan(-.5));
  });

  test('the courtyard star stays locked until enough coins are collected', () {
    final world = World();
    expect(world.faces.any((face) => face.tag == 'goal'), isFalse);
    walkTo(world, world.goal.x, world.goal.z);
    expect(world.collectedCoins, lessThan(world.coinsRequired));
    expect(world.won, isFalse);
  });

  test('reset restores all coins and the spawn', () {
    final world = World();
    walkTo(world, 0, 3);
    expect(world.collectedCoins, 1);
    world.reset();
    expect(world.collectedCoins, 0);
    expect(world.won, isFalse);
    expect(world.player.x, 0);
    expect(world.player.y, 0);
    expect(world.player.z, 5);
  });
}
