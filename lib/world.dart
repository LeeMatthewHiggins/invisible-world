import 'dart:math' as math;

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

/// A running and jumping scene built from oriented planar faces for the
/// quantitative-invisibility solver.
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
    bool goalVisible,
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
  bool get goalVisible => collectedCoins >= coinsRequired && !won;
  static const playerRadius = WorldDefinition.explorerRadius;
  static const playerHeight = WorldDefinition.explorerHeight;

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
    if (!dt.isFinite || dt <= 0) return;
    dt = dt.clamp(0, 0.05);
    time += dt;
    final input = _advanceMotion(dt, inputX, inputZ, sprint);
    _updateJump(jump);
    // Bound each displacement so narrow contacts cannot be skipped at low FPS.
    final steps = (dt * 120).ceil();
    final step = dt / steps;
    for (var i = 0; i < steps; i++) {
      final old = player;
      final horizontal = _moveHorizontally(old, input.x, input.z, step);
      _moveVertically(old, horizontal.x, horizontal.z, step);
      _respawnIfFallen();
      _updateCollectibles();
    }
  }

  ({double x, double z}) _advanceMotion(
    double dt,
    double inputX,
    double inputZ,
    bool sprint,
  ) {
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
    return (x: inputX, z: inputZ);
  }

  void _updateJump(bool jump) {
    if (jump && !_jumpHeld && grounded) {
      _verticalSpeed = 8.5;
      grounded = false;
    }
    _jumpHeld = jump;
  }

  ({double x, double z}) _moveHorizontally(
    V3 old,
    double inputX,
    double inputZ,
    double dt,
  ) {
    final nx = old.x + inputX * _speed * dt;
    final nz = old.z + inputZ * _speed * dt;
    var x = nx, z = nz;
    if (_blocked(x, old.z, old.y)) x = old.x;
    if (_blocked(x, z, old.y)) z = old.z;
    return (x: x, z: z);
  }

  bool _blocked(double x, double z, double feet) {
    for (final p in platforms) {
      if (p.solid &&
          feet < p.top &&
          feet + playerHeight > p.bottom &&
          p.contains(x, z, playerRadius)) {
        return true;
      }
    }
    for (final pipe in pipes) {
      if (pipe.blocks(x, z, feet, playerRadius, playerHeight)) return true;
    }
    return feet < 0 &&
        feet + playerHeight > -islandThickness &&
        _overlapsIsland(x, z);
  }

  // Support/collision uses the whole character envelope. A center-only test
  // lets its feet or arms pass through the island wall when stepping off.
  bool _overlapsIsland(double x, double z) {
    if (_onIsland(x, z)) return true;
    for (var i = 0; i < _islandRim.length; i++) {
      final a = _islandRim[i], b = _islandRim[(i + 1) % _islandRim.length];
      final dx = b.x - a.x, dz = b.z - a.z;
      final t = (((x - a.x) * dx + (z - a.z) * dz) / (dx * dx + dz * dz)).clamp(
        0.0,
        1.0,
      );
      final px = x - a.x - t * dx, pz = z - a.z - t * dz;
      if (px * px + pz * pz <= playerRadius * playerRadius) return true;
    }
    return false;
  }

  void _moveVertically(V3 old, double nx, double nz, double dt) {
    _verticalSpeed -= 20 * dt;
    double ny = old.y + _verticalSpeed * dt;
    grounded = false;
    final landing = _landingHeight(old, nx, ny, nz);
    if (landing != null && _verticalSpeed <= 0) {
      ny = landing;
      _verticalSpeed = 0;
      grounded = true;
    }
    player = V3(nx, ny, nz);
  }

  double? _landingHeight(V3 old, double nx, double ny, double nz) {
    double? landing;
    if (_overlapsIsland(nx, nz) && old.y >= 0 && ny <= 0) {
      landing = 0;
    }
    if (_verticalSpeed <= 0) {
      landing = _platformLanding(old.y, nx, ny, nz, landing);
    }
    if (_verticalSpeed <= 0) {
      landing = _pipeLanding(old.y, nx, ny, nz, landing);
    }
    return landing;
  }

  // Retain the highest surface crossed while falling. Membership in the
  // platform/rim/mouth is checked first by each caller.
  bool _crossesLandingSurface(
    double oldY,
    double ny,
    double top,
    double? landing,
  ) => oldY >= top && ny <= top && (landing == null || top > landing);

  double? _platformLanding(
    double oldY,
    double nx,
    double ny,
    double nz,
    double? landing,
  ) {
    for (final p in platforms) {
      if (p.contains(nx, nz, playerRadius) &&
          _crossesLandingSurface(oldY, ny, p.top, landing)) {
        landing = p.top;
      }
    }
    return landing;
  }

  double? _pipeLanding(
    double oldY,
    double nx,
    double ny,
    double nz,
    double? landing,
  ) {
    for (final pipe in pipes) {
      if (pipe.supportsRim(nx, nz, playerRadius) &&
          _crossesLandingSurface(oldY, ny, pipe.top, landing)) {
        landing = pipe.top;
      }
      if (pipe.insideMouth(nx, nz, -playerRadius) &&
          _crossesLandingSurface(oldY, ny, Pipe.floorHeight, landing)) {
        landing = Pipe.floorHeight;
      }
    }
    return landing;
  }

  void _respawnIfFallen() {
    if (player.y < -10) {
      player = const V3(0, 0, 5);
      grounded = true;
      _verticalSpeed = 0;
      _speed = 0;
    }
  }

  V3 _coinPosition(int index) =>
      coins[index].position + V3(0, math.sin(time * 2.7 + index) * 0.09, 0);

  V3 get _goalPosition => goal + V3(0, 0.22 * math.sin(time * 1.8), 0);

  bool _touchesCollectible(V3 center, double radius, double halfHeight) {
    final dx = player.x - center.x, dz = player.z - center.z;
    final reach = playerRadius + radius + .01;
    return dx * dx + dz * dz < reach * reach &&
        player.y + WorldDefinition.explorerMinY < center.y + halfHeight &&
        player.y + playerHeight > center.y - halfHeight;
  }

  void _updateCollectibles() {
    for (var i = 0; i < coins.length; i++) {
      if (!coins[i].collected &&
          _touchesCollectible(_coinPosition(i), .27, .31)) {
        coins[i].collected = true;
      }
    }
    if (goalVisible && _touchesCollectible(_goalPosition, .69, .65)) won = true;
  }

  bool _coinsMatchCache() {
    if (_cachedCoinState.length != coins.length) return false;
    for (var i = 0; i < coins.length; i++) {
      final previous = _cachedCoinState[i];
      if (!identical(previous.$1, coins[i]) ||
          previous.$2 != coins[i].collected) {
        return false;
      }
    }
    return true;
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
      goalVisible: goalVisible,
    );
    final sameCoins = _coinsMatchCache();
    if (_cachedFaces != null && state == _cachedMeshState && sameCoins) {
      return _cachedFaces!;
    }
    final result = List<Face3>.of(_landscape);
    for (var i = 0; i < coins.length; i++) {
      if (coins[i].collected) continue;
      final p = _coinPosition(i);
      appendCoin(result, p, time * 1.7 + i * 0.35);
    }
    if (goalVisible) appendStar(result, _goalPosition, time * 0.7);
    appendExplorer(
      result,
      player: player,
      facing: facing,
      step: _step,
      speed: _speed,
      grounded: grounded,
    );
    _cachedMeshState = state;
    _cachedCoinState = [for (final coin in coins) (coin, coin.collected)];
    return _cachedFaces = List<Face3>.unmodifiable(result);
  }
}
