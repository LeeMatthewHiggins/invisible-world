import 'dart:math' as math;
import 'dart:ui';

import 'geometry.dart';
import 'scene/colliders.dart';
import 'scene/world_definition.dart';
import 'scene/landscape.dart';
import 'scene/explorer.dart';
import 'scene/mesh_primitives.dart';
export 'scene/colliders.dart';

class Coin {
  final V3 position;
  bool collected = false;
  Coin(this.position);
}

/// A small, original running and jumping playground. All meshes are lists of
/// Canvas polygons; there is no 3D engine or graphics package behind this world.
class World {
  V3 player = const V3(0, 0, 5);
  double facing = math.pi;
  bool grounded = true;
  bool won = false;
  double time = 0;
  double _verticalSpeed = 0;
  double _speed = 0;
  double _step = 0;
  bool _jumpHeld = false;
  final List<Face3> _landscape = buildLandscape();
  List<Face3>? _cachedFaces;
  ({
    double time,
    double x,
    double y,
    double z,
    double facing,
    double step,
    double speed,
    bool grounded,
    bool won,
  })?
  _cachedMeshState;
  List<(Coin, bool)> _cachedCoinState = const [];

  static const islandSides = WorldDefinition.islandSides;
  static const islandRadius = WorldDefinition.islandRadius;
  static const islandThickness = WorldDefinition.islandThickness;
  static const islandCenterZ = WorldDefinition.islandCenterZ;
  final _islandRim = WorldDefinition.islandRim;
  final platforms = WorldDefinition.platforms;
  final pipes = WorldDefinition.pipes;
  final List<Coin> coins = [
    for (final p in WorldDefinition.coinPositions) Coin(p),
  ];

  int get collectedCoins => coins.where((c) => c.collected).length;
  int get collected => collectedCoins;
  int get totalCoins => coins.length;
  int get coinsRequired => 8;
  V3 get goal => const V3(-3.3, 0.95, -1.55);

  World();

  void reset() {
    player = const V3(0, 0, 5);
    facing = math.pi;
    grounded = true;
    won = false;
    _verticalSpeed = 0;
    _speed = 0;
    _step = 0;
    _jumpHeld = false;
    for (final coin in coins) {
      coin.collected = false;
    }
  }

  bool _onIsland(double x, double z, [double inset = 0]) {
    // The regular polygon's inward half-planes match its rendered edges.
    // A circular distance test would leave invisible ground beyond each chord.
    for (var i = 0; i < _islandRim.length; i++) {
      final a = _islandRim[i], b = _islandRim[(i + 1) % _islandRim.length];
      final dx = b.x - a.x, dz = b.z - a.z;
      final side = dx * (z - a.z) - dz * (x - a.x);
      if (side < inset * math.sqrt(dx * dx + dz * dz)) return false;
    }
    return true;
  }

  void update(
    double dt,
    double inputX,
    double inputZ, {
    bool jump = false,
    bool sprint = false,
  }) {
    dt = dt.clamp(0, 0.05);
    time += dt;
    final length = math.sqrt(inputX * inputX + inputZ * inputZ);
    if (length > 1) {
      inputX /= length;
      inputZ /= length;
    }
    final moving = length > 0.05;
    _speed +=
        ((moving ? (sprint ? 6.3 : 4.5) : 0) - _speed) * math.min(1, dt * 13);
    if (moving) {
      facing = math.atan2(inputX, inputZ);
      _step += dt * _speed * 2.8;
    }
    if (jump && !_jumpHeld && grounded) {
      _verticalSpeed = 8.5;
      grounded = false;
    }
    _jumpHeld = jump;
    final old = player;
    double nx = old.x + inputX * _speed * dt;
    double nz = old.z + inputZ * _speed * dt;
    // Resolve the horizontal axes separately to slide along walls.
    for (final p in platforms) {
      if (!p.solid || old.y >= p.top - 0.05 || old.y + 1.1 <= p.bottom) {
        continue;
      }
      if (p.contains(nx, old.z, 0.25) && !p.contains(old.x, old.z, 0.24)) {
        nx = old.x;
      }
      if (p.contains(nx, nz, 0.25) && !p.contains(nx, old.z, 0.24)) {
        nz = old.z;
      }
    }
    for (final pipe in pipes) {
      if (pipe.blocks(nx, old.z, old.y) &&
          !pipe.blocks(old.x, old.z, old.y, .24)) {
        nx = old.x;
      }
      if (pipe.blocks(nx, nz, old.y) && !pipe.blocks(nx, old.z, old.y, .24)) {
        nz = old.z;
      }
    }
    _verticalSpeed -= 20 * dt;
    double ny = old.y + _verticalSpeed * dt;
    grounded = false;
    double? landing;
    if (_onIsland(nx, nz) && old.y >= -0.02 && ny <= 0) {
      landing = 0;
    }
    if (_verticalSpeed <= 0) {
      for (final p in platforms) {
        if (p.contains(nx, nz, 0.12) &&
            old.y >= p.top - 0.06 &&
            ny <= p.top &&
            (landing == null || p.top > landing)) {
          landing = p.top;
        }
      }
    }
    if (_verticalSpeed <= 0) {
      for (final pipe in pipes) {
        if (pipe.supportsRim(nx, nz) &&
            old.y >= pipe.top - .06 &&
            ny <= pipe.top &&
            (landing == null || pipe.top > landing)) {
          landing = pipe.top;
        }
        if (pipe.insideMouth(nx, nz, .12) &&
            old.y >= Pipe.floorHeight - .06 &&
            ny <= Pipe.floorHeight &&
            (landing == null || Pipe.floorHeight > landing)) {
          landing = Pipe.floorHeight;
        }
      }
    }
    if (landing != null && _verticalSpeed <= 0) {
      ny = landing;
      _verticalSpeed = 0;
      grounded = true;
    }
    player = V3(nx, ny, nz);
    if (ny < -10) {
      player = const V3(0, 0, 5);
      grounded = true;
      _verticalSpeed = 0;
      _speed = 0;
    }
    for (final coin in coins) {
      if (!coin.collected &&
          (player + const V3(0, 0.7, 0) - coin.position).length < 0.9) {
        coin.collected = true;
      }
    }
    if (collectedCoins >= coinsRequired &&
        (player + const V3(0, 0.75, 0) - goal).length < 1.2) {
      won = true;
    }
  }

  /// An immutable snapshot, reused only while every geometry input is equal.
  /// Camera/hover repaints of a paused world need no animated mesh rebuild.
  List<Face3> get faces {
    final state = (
      time: time,
      x: player.x,
      y: player.y,
      z: player.z,
      facing: facing,
      step: _step,
      speed: _speed,
      grounded: grounded,
      won: won,
    );
    var sameCoins = _cachedCoinState.length == coins.length;
    if (sameCoins) {
      for (var i = 0; i < coins.length; i++) {
        final previous = _cachedCoinState[i];
        if (!identical(previous.$1, coins[i]) ||
            previous.$2 != coins[i].collected) {
          sameCoins = false;
          break;
        }
      }
    }
    if (_cachedFaces != null && state == _cachedMeshState && sameCoins) {
      return _cachedFaces!;
    }
    final result = List<Face3>.of(_landscape);
    for (var i = 0; i < coins.length; i++) {
      if (coins[i].collected) continue;
      final p = coins[i].position + V3(0, math.sin(time * 2.7 + i) * 0.09, 0);
      appendCoin(result, p, time * 1.7 + i * 0.35);
    }
    appendStar(
      result,
      goal + V3(0, 0.22 * math.sin(time * 1.8), 0),
      time * 0.7,
      won ? const Color(0xffe6fff6) : const Color(0xffffd66b),
    );
    // A soft polygonal contact shadow follows the explorer.
    double floor = 0;
    for (final p in platforms) {
      if (p.contains(player.x, player.z) && p.top <= player.y + 0.1) {
        floor = math.max(floor, p.top);
      }
    }
    for (final pipe in pipes) {
      if (pipe.supportsRim(player.x, player.z) && pipe.top <= player.y + .1) {
        floor = math.max(floor, pipe.top);
      } else if (pipe.insideMouth(player.x, player.z) &&
          Pipe.floorHeight <= player.y + .1) {
        floor = math.max(floor, Pipe.floorHeight);
      }
    }
    if (_onIsland(player.x, player.z)) {
      appendDisc(
        result,
        V3(player.x, floor + 0.022, player.z),
        0.40 + math.min(0.35, (player.y - floor) * 0.07),
        const Color(0x44333c40),
        12,
        unlit: true,
        tag: 'shadow',
      );
    }
    appendExplorer(
      result,
      player: player,
      facing: facing,
      step: _step,
      speed: _speed,
      grounded: grounded,
    );
    // Castle flag is the only animated landscape mesh.
    final wave = math.sin(time * 3.2) * 0.17;
    result.add(
      Face3(
        [
          const V3(-3.3, 5.1, -4.65),
          const V3(-3.3, 5.8, -4.65),
          V3(-2.2, 5.55, -4.65 + wave),
          V3(-2.2, 5.05, -4.65 + wave),
        ],
        const Color(0xffffb95b),
        doubleSided: true,
        tag: 'flag',
      ),
    );
    _cachedMeshState = state;
    _cachedCoinState = [for (final coin in coins) (coin, coin.collected)];
    return _cachedFaces = List<Face3>.unmodifiable(result);
  }
}
