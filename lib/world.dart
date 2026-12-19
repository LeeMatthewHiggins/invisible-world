import 'dart:math' as math;
import 'dart:ui';

import 'geometry.dart';

class Coin {
  final V3 position;
  bool collected = false;
  Coin(this.position);
}

class Platform {
  final double x, z, width, depth, top;
  final double bottom;
  final bool solid;
  const Platform(
    this.x,
    this.z,
    this.width,
    this.depth,
    this.top, {
    this.bottom = 0,
    this.solid = true,
  });

  bool contains(double px, double pz, [double margin = 0]) =>
      (px - x).abs() <= width / 2 + margin &&
      (pz - z).abs() <= depth / 2 + margin;
}

/// A low-sided hollow pipe. The collision footprint uses the same octagonal
/// cross-section as the mesh, including the open mouth and walkable rim.
class Pipe {
  static const sides = 8;
  static const bodyRadius = .72;
  static const rimRadius = .84;
  static const innerRadius = .48;
  static const rimHeight = .24;
  static const floorHeight = .08;
  static final _normals = List.generate(sides, (i) {
    final angle = (i + .5) * 2 * math.pi / sides;
    return (math.cos(angle), math.sin(angle));
  });
  static final _apothemFactor = math.cos(math.pi / sides);

  final double x, z, top;
  const Pipe(this.x, this.z, this.top);

  bool _contains(double px, double pz, double radius, double margin) {
    final limit = radius * _apothemFactor + margin;
    for (final (nx, nz) in _normals) {
      if ((px - x) * nx + (pz - z) * nz > limit) return false;
    }
    return true;
  }

  bool insideMouth(double px, double pz, [double margin = 0]) =>
      _contains(px, pz, innerRadius, margin);

  bool supportsRim(double px, double pz, [double margin = .12]) =>
      _contains(px, pz, rimRadius, margin) && !insideMouth(px, pz, -margin);

  bool blocks(double px, double pz, double feet, [double margin = .25]) {
    if (feet >= top - .05 || feet + 1.1 <= 0) return false;
    final highestContact = math.min(top, feet + 1.1);
    final flare = ((highestContact - (top - rimHeight)) / rimHeight).clamp(
      0.0,
      1.0,
    );
    final radius = bodyRadius + (rimRadius - bodyRadius) * flare;
    return _contains(px, pz, radius, margin) && !insideMouth(px, pz, -margin);
  }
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
  double _respawnCooldown = 0;
  bool _jumpHeld = false;
  final List<Face3> _landscape = [];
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

  static const islandSides = 20;
  static const islandRadius = 10.4;
  static const islandThickness = 1.4;
  static const islandCenterZ = 0.25;

  // One shared ring defines both the visible rim and the walkable boundary.
  late final List<V3> _islandRim = List<V3>.unmodifiable(
    List.generate(islandSides, (i) {
      final angle = 2 * math.pi * i / islandSides;
      return V3(
        math.cos(angle) * islandRadius,
        0,
        math.sin(angle) * islandRadius + islandCenterZ,
      );
    }),
  );

  final List<Platform> platforms = const [
    // The castle keeps its physical walls; the meadow has no raised blocks.
    Platform(-3.3, -4.65, 4.1, 3.3, 3.0),
  ];

  final List<Pipe> pipes = const [
    Pipe(3.2, -4.4, 1.15),
    Pipe(6.3, -4.6, 1.50),
    Pipe(8.0, -1.7, .90),
  ];

  final List<Coin> coins = [
    Coin(const V3(0, 0.75, 3.0)),
    Coin(const V3(-1.8, 0.75, 2.0)),
    Coin(const V3(-4.5, 0.75, 3.0)),
    Coin(const V3(-3.5, 0.75, 6.0)),
    Coin(const V3(0, 0.75, 7.0)),
    Coin(const V3(4.5, 0.75, 5.5)),
    Coin(const V3(6.5, 0.75, 1.3)),
    Coin(const V3(3.0, 0.75, -1.7)),
  ];

  int get collectedCoins => coins.where((c) => c.collected).length;
  int get collected => collectedCoins;
  int get totalCoins => coins.length;
  int get coinsRequired => 8;
  V3 get goal => const V3(-3.3, 0.95, -1.55);

  World() {
    _buildLandscape();
  }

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
    _respawnCooldown = math.max(0, _respawnCooldown - dt);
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
      _respawnCooldown = 1.0;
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
      _coin(result, p, time * 1.7 + i * 0.35);
    }
    _star(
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
      _disc(
        result,
        V3(player.x, floor + 0.022, player.z),
        0.40 + math.min(0.35, (player.y - floor) * 0.07),
        const Color(0x44333c40),
        12,
        unlit: true,
        tag: 'shadow',
      );
    }
    _explorer(result);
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

  void _buildLandscape() {
    const grass = Color(0xff77c96b);
    const cliff = Color(0xffe3b684);
    const stone = Color(0xffc7d9d4);
    final bottom = [for (final p in _islandRim) V3(p.x, -islandThickness, p.z)];
    const inside = V3(0, -islandThickness / 2, islandCenterZ);
    // A closed prism: one planar grass face, one bottom, and twenty walls.
    _face(_landscape, _islandRim, grass, inside, tag: 'terrain');
    _face(_landscape, bottom, const Color(0xffb49170), inside, tag: 'island');
    for (var i = 0; i < islandSides; i++) {
      final j = (i + 1) % islandSides;
      _face(
        _landscape,
        [_islandRim[i], _islandRim[j], bottom[j], bottom[i]],
        cliff,
        inside,
        tag: 'island',
      );
    }

    // Shallow sapphire pond and cream shoreline, clear of the main course.
    _disc(
      _landscape,
      const V3(-6.9, 0.015, -0.0),
      2.0,
      const Color(0xffe8d8a4),
      16,
    );
    _disc(
      _landscape,
      const V3(-6.9, 0.03, -0.0),
      1.72,
      const Color(0xff4bb7d1),
      16,
      unlit: true,
    );
    _disc(
      _landscape,
      const V3(-6.9, 0.04, -0.15),
      1.19,
      const Color(0xff61cddd),
      12,
      unlit: true,
    );
    for (var i = 0; i < 3; i++) {
      _box(
        _landscape,
        V3(-7.3 + i * 0.5, 0.052, -0.9 + i * 0.48),
        0.7,
        0.008,
        0.05,
        const Color(0xffb0efed),
        unlit: true,
      );
    }

    // One uninterrupted convex top face from spawn to the castle steps.
    // The closed slab extends into the soil rather than floating as a sheet.
    const pathTop = [
      V3(-0.85, 0.018, 6.2),
      V3(0.85, 0.018, 6.2),
      V3(-2.45, 0.018, -1.85),
      V3(-4.15, 0.018, -1.85),
    ];
    final pathBottom = [for (final p in pathTop) V3(p.x, -0.12, p.z)];
    const pathInside = V3(-1.65, -0.051, 2.175);
    const pathColor = Color(0xffdcca97);
    _face(_landscape, pathTop, pathColor, pathInside, tag: 'path');
    _face(_landscape, pathBottom, pathColor, pathInside, tag: 'path');
    for (var i = 0; i < pathTop.length; i++) {
      final j = (i + 1) % pathTop.length;
      _face(
        _landscape,
        [pathTop[i], pathTop[j], pathBottom[j], pathBottom[i]],
        pathColor,
        pathInside,
        tag: 'path',
      );
    }
    _castle();
    for (final pipe in pipes) {
      _pipe(pipe);
    }
    _tree(-8.1, 3.5, 1.0);
    _tree(-7.6, -6.0, 1.1);
    _tree(7.5, 5.0, 1.0);
    for (final p in const [V3(-8.7, 0, 1.9), V3(2.3, 0, 7.7)]) {
      _bush(p, 0.55);
    }
    // Small stone markers flank the entry path.
    for (final x in [-1.0, 1.0]) {
      _box(_landscape, V3(x, 0.24, 7.8), 0.5, 0.48, 0.5, stone);
      _cone(
        _landscape,
        V3(x, 0.48, 7.8),
        0.38,
        0.45,
        const Color(0xfff0d7ab),
        4,
      );
    }
  }

  void _pipe(Pipe pipe) {
    List<V3> ring(double radius, double y) => List.generate(Pipe.sides, (i) {
      final angle = i * 2 * math.pi / Pipe.sides;
      return V3(
        pipe.x + radius * math.cos(angle),
        y,
        pipe.z + radius * math.sin(angle),
      );
    });
    final base = ring(Pipe.bodyRadius, 0);
    final shoulder = ring(Pipe.bodyRadius, pipe.top - Pipe.rimHeight);
    final rim = ring(Pipe.rimRadius, pipe.top);
    final inner = ring(Pipe.innerRadius, pipe.top);
    final cavityFloor = ring(Pipe.innerRadius, Pipe.floorHeight);
    void face(List<V3> vertices, Color color) {
      _landscape.add(Face3(vertices, color, tag: 'pipe'));
    }

    // These explicitly wound quads make a closed, concave cup solid. The
    // mouth is actual empty space, not a dark disc painted over a cylinder.
    for (var i = 0; i < Pipe.sides; i++) {
      final j = (i + 1) % Pipe.sides;
      face([
        base[i],
        shoulder[i],
        shoulder[j],
        base[j],
      ], const Color(0xff36a86b));
      face([shoulder[i], rim[i], rim[j], shoulder[j]], const Color(0xff45bd79));
      face([rim[i], inner[i], inner[j], rim[j]], const Color(0xff76db96));
      face([
        cavityFloor[i],
        cavityFloor[j],
        inner[j],
        inner[i],
      ], const Color(0xff24684d));
    }
    face(base, const Color(0xff29774f));
    face(cavityFloor.reversed.toList(), const Color(0xff286b4e));
  }

  void _castle() {
    const ivory = Color(0xfff4e3bf);
    const roof = Color(0xffef785d);
    const roofDark = Color(0xffc95249);
    const trim = Color(0xffffefce);
    _box(_landscape, const V3(-3.3, 1.5, -4.65), 4.1, 3.0, 3.3, ivory);
    _box(
      _landscape,
      const V3(-3.3, 0.23, -4.65),
      4.5,
      0.46,
      3.7,
      const Color(0xffd3c8ae),
    );
    _box(_landscape, const V3(-3.3, 3.0, -4.65), 4.4, 0.24, 3.6, trim);
    _roof(_landscape, const V3(-3.3, 3.1, -4.65), 4.6, 3.8, 1.25, roof);
    _box(
      _landscape,
      const V3(-3.3, 5.0, -4.65),
      0.065,
      1.6,
      0.065,
      const Color(0xff725847),
    );
    for (final x in [-5.55, -1.05]) {
      for (final z in [-6.25, -2.95]) {
        _cylinder(_landscape, V3(x, 0, z), 0.73, 3.45, ivory, 8);
        _cylinder(_landscape, V3(x, 3.16, z), 0.87, 0.34, trim, 8);
        _cone(_landscape, V3(x, 3.5, z), 1.02, 1.52, roof, 8);
        _cylinder(
          _landscape,
          V3(x, 4.92, z),
          0.07,
          0.32,
          const Color(0xffffd578),
          6,
        );
        _box(
          _landscape,
          V3(x, 2.45, z + 0.733),
          0.25,
          0.62,
          0.012,
          const Color(0xff537582),
        );
        _box(_landscape, V3(x, 2.42, z + 0.748), 0.035, 0.61, 0.012, trim);
      }
    }
    // Arched wooden door on the facade, assembled as a short polygon.
    _landscape.add(
      Face3(
        const [
          V3(-3.91, 0.02, -2.991),
          V3(-2.69, 0.02, -2.991),
          V3(-2.69, 1.18, -2.991),
          V3(-2.86, 1.50, -2.991),
          V3(-3.30, 1.67, -2.991),
          V3(-3.74, 1.50, -2.991),
          V3(-3.91, 1.18, -2.991),
        ],
        const Color(0xff795448),
        doubleSided: true,
      ),
    );
    _box(
      _landscape,
      const V3(-3.3, 0.67, -2.97),
      0.035,
      1.34,
      0.018,
      const Color(0xff503e38),
    );
    _box(
      _landscape,
      const V3(-3.13, 0.75, -2.94),
      0.075,
      0.075,
      0.04,
      const Color(0xffffd172),
    );
    for (final x in [-4.3, -2.3]) {
      _box(
        _landscape,
        V3(x, 2.20, -2.99),
        0.48,
        0.70,
        0.018,
        const Color(0xff638e97),
      );
      _box(_landscape, V3(x, 2.20, -2.969), 0.045, 0.70, 0.018, trim);
      _box(_landscape, V3(x, 2.20, -2.952), 0.48, 0.045, 0.018, trim);
      _box(_landscape, V3(x, 1.82, -2.94), 0.60, 0.10, 0.18, trim);
    }
    _box(
      _landscape,
      const V3(-3.3, 0.07, -2.55),
      1.75,
      0.14,
      0.85,
      const Color(0xffe3d6b8),
    );
    _box(
      _landscape,
      const V3(-3.3, 0.025, -1.98),
      2.0,
      0.05,
      0.4,
      const Color(0xffe3d6b8),
    );
    // A circular rose window on the roof-facing gable.
    _box(_landscape, const V3(-3.3, 3.15, -2.65), 0.92, 0.68, 0.12, roofDark);
  }

  void _tree(double x, double z, double scale) {
    _cylinder(
      _landscape,
      V3(x, 0, z),
      0.14 * scale,
      0.9 * scale,
      const Color(0xff97704f),
      5,
    );
    _cone(
      _landscape,
      V3(x, 0.55 * scale, z),
      0.90 * scale,
      1.65 * scale,
      const Color(0xff398a64),
      7,
    );
    _cone(
      _landscape,
      V3(x, 1.15 * scale, z),
      0.69 * scale,
      1.55 * scale,
      const Color(0xff4aab74),
      7,
    );
    _cone(
      _landscape,
      V3(x, 1.85 * scale, z),
      0.46 * scale,
      1.15 * scale,
      const Color(0xff6dc586),
      7,
    );
  }

  void _bush(V3 p, double radius) {
    _octahedron(
      _landscape,
      p + V3(0, radius * 0.65, 0),
      radius,
      const Color(0xff4ba96e),
    );
    _octahedron(
      _landscape,
      p + V3(radius * 0.6, radius * 0.45, 0.05),
      radius * 0.7,
      const Color(0xff6fc782),
    );
  }

  void _explorer(List<Face3> target) {
    final local = <Face3>[];
    const blue = Color(0xff417bbc);
    const skin = Color(0xffffc39b);
    const red = Color(0xfff27350);
    const shoe = Color(0xff5d4a47);
    final swing = grounded ? math.sin(_step) * math.min(1, _speed / 3) : 0.65;
    _box(local, V3(-0.16, 0.13, swing * 0.11 + 0.06), 0.24, 0.24, 0.38, shoe);
    _box(local, V3(0.16, 0.13, -swing * 0.11 + 0.06), 0.24, 0.24, 0.38, shoe);
    _box(local, V3(-0.15, 0.36, swing * 0.09), 0.21, 0.32, 0.24, blue);
    _box(local, V3(0.15, 0.36, -swing * 0.09), 0.21, 0.32, 0.24, blue);
    _box(local, const V3(0, 0.69, 0), 0.53, 0.48, 0.32, red);
    _box(local, const V3(0, 0.53, 0.03), 0.46, 0.25, 0.34, blue);
    _box(local, const V3(-0.15, 0.73, 0.176), 0.08, 0.27, 0.026, blue);
    _box(local, const V3(0.15, 0.73, 0.176), 0.08, 0.27, 0.026, blue);
    _box(
      local,
      V3(-0.37, 0.61 + swing * 0.06, -swing * 0.12),
      0.19,
      0.35,
      0.23,
      red,
    );
    _box(
      local,
      V3(0.37, 0.61 - swing * 0.06, swing * 0.12),
      0.19,
      0.35,
      0.23,
      red,
    );
    _box(
      local,
      V3(-0.37, 0.43 + swing * 0.06, -swing * 0.12),
      0.20,
      0.19,
      0.24,
      skin,
    );
    _box(
      local,
      V3(0.37, 0.43 - swing * 0.06, swing * 0.12),
      0.20,
      0.19,
      0.24,
      skin,
    );
    _box(local, const V3(0, 1.03, 0.01), 0.43, 0.38, 0.39, skin);
    _box(
      local,
      const V3(0, 1.13, -0.16),
      0.45,
      0.25,
      0.12,
      const Color(0xff72503e),
    );
    _box(local, const V3(0, 1.23, 0.01), 0.50, 0.15, 0.44, red);
    _box(local, const V3(0, 1.19, 0.23), 0.43, 0.06, 0.22, red);
    _box(local, const V3(0, 1.01, 0.235), 0.13, 0.12, 0.13, skin);
    for (final x in [-0.12, 0.12]) {
      _box(
        local,
        V3(x, 1.09, 0.212),
        0.052,
        0.075,
        0.015,
        const Color(0xff303c4b),
      );
    }
    final c = math.cos(facing), s = math.sin(facing);
    for (final face in local) {
      target.add(
        Face3(
          face.vertices
              .map(
                (v) => player + V3(v.x * c + v.z * s, v.y, -v.x * s + v.z * c),
              )
              .toList(),
          face.color,
          tag: 'explorer',
        ),
      );
    }
  }
}

Color _tone(Color c, double f) => Color.fromARGB(
  (c.a * 255).round(),
  (c.r * f * 255).round().clamp(0, 255),
  (c.g * f * 255).round().clamp(0, 255),
  (c.b * f * 255).round().clamp(0, 255),
);

void _face(
  List<Face3> out,
  List<V3> vertices,
  Color color,
  V3 inside, {
  bool unlit = false,
  String tag = '',
}) {
  final normal = (vertices[1] - vertices[0]).cross(vertices[2] - vertices[0]);
  final center = vertices.reduce((a, b) => a + b) * (1 / vertices.length);
  out.add(
    Face3(
      normal.dot(center - inside) < 0 ? vertices.reversed.toList() : vertices,
      color,
      unlit: unlit,
      tag: tag,
    ),
  );
}

void _box(
  List<Face3> out,
  V3 c,
  double w,
  double h,
  double d,
  Color color, {
  bool unlit = false,
}) {
  final x = w / 2, y = h / 2, z = d / 2;
  final v = [
    c + V3(-x, -y, -z),
    c + V3(x, -y, -z),
    c + V3(x, -y, z),
    c + V3(-x, -y, z),
    c + V3(-x, y, -z),
    c + V3(x, y, -z),
    c + V3(x, y, z),
    c + V3(-x, y, z),
  ];
  for (final f in const [
    [0, 3, 2, 1],
    [4, 5, 6, 7],
    [0, 1, 5, 4],
    [1, 2, 6, 5],
    [2, 3, 7, 6],
    [3, 0, 4, 7],
  ]) {
    _face(out, f.map((i) => v[i]).toList(), color, c, unlit: unlit);
  }
}

void _disc(
  List<Face3> out,
  V3 c,
  double radius,
  Color color,
  int sides, {
  bool unlit = false,
  String tag = '',
}) {
  final points = List.generate(sides, (i) {
    final a = -i * math.pi * 2 / sides;
    return c + V3(radius * math.cos(a), 0, radius * math.sin(a));
  });
  out.add(Face3(points, color, unlit: unlit, tag: tag));
}

void _cylinder(
  List<Face3> out,
  V3 base,
  double radius,
  double h,
  Color color,
  int sides,
) {
  final bottom = List.generate(sides, (i) {
    final a = i * math.pi * 2 / sides;
    return base + V3(radius * math.cos(a), 0, radius * math.sin(a));
  });
  final top = bottom.map((p) => p + V3(0, h, 0)).toList();
  final inside = base + V3(0, h * 0.5, 0);
  _face(out, top, color, inside);
  for (var i = 0; i < sides; i++) {
    final j = (i + 1) % sides;
    _face(
      out,
      [bottom[i], bottom[j], top[j], top[i]],
      _tone(color, 0.95 + (i % 3) * 0.025),
      inside,
    );
  }
}

void _cone(
  List<Face3> out,
  V3 base,
  double radius,
  double h,
  Color color,
  int sides,
) {
  final apex = base + V3(0, h, 0);
  for (var i = 0; i < sides; i++) {
    final a = i * math.pi * 2 / sides, b = (i + 1) * math.pi * 2 / sides;
    _face(
      out,
      [
        base + V3(radius * math.cos(a), 0, radius * math.sin(a)),
        base + V3(radius * math.cos(b), 0, radius * math.sin(b)),
        apex,
      ],
      _tone(color, 0.90 + (i % 4) * 0.05),
      base + V3(0, h * 0.3, 0),
    );
  }
}

void _roof(
  List<Face3> out,
  V3 base,
  double width,
  double depth,
  double height,
  Color color,
) {
  final a = base + V3(-width / 2, 0, -depth / 2);
  final b = base + V3(width / 2, 0, -depth / 2);
  final c = base + V3(width / 2, 0, depth / 2);
  final d = base + V3(-width / 2, 0, depth / 2);
  final e = base + V3(-width * 0.28, height, 0);
  final f = base + V3(width * 0.28, height, 0);
  final inside = base + V3(0, 0.3, 0);
  for (final v in [
    [a, b, f, e],
    [b, c, f],
    [c, d, e, f],
    [d, a, e],
  ]) {
    _face(out, v, color, inside);
  }
}

void _octahedron(List<Face3> out, V3 c, double r, Color color) {
  final ring = [
    c + V3(r, 0, 0),
    c + V3(0, 0, r),
    c + V3(-r, 0, 0),
    c + V3(0, 0, -r),
  ];
  for (var i = 0; i < 4; i++) {
    final j = (i + 1) % 4;
    _face(out, [ring[i], ring[j], c + V3(0, r, 0)], color, c);
    _face(out, [ring[i], ring[j], c + V3(0, -r, 0)], color, c);
  }
}

void _coin(List<Face3> out, V3 center, double rotation) {
  final c = math.cos(rotation), s = math.sin(rotation);
  V3 transform(double x, double y, double z) =>
      center + V3(x * c + z * s, y, -x * s + z * c);
  final front = <V3>[], back = <V3>[];
  for (var i = 0; i < 8; i++) {
    final a = i * math.pi / 4;
    front.add(transform(math.cos(a) * 0.26, math.sin(a) * 0.31, 0.055));
    back.add(transform(math.cos(a) * 0.26, math.sin(a) * 0.31, -0.055));
  }
  _face(out, front, const Color(0xffffdc6d), center, unlit: true);
  _face(out, back, const Color(0xffffc145), center, unlit: true);
  for (var i = 0; i < 8; i++) {
    final j = (i + 1) % 8;
    _face(
      out,
      [front[i], front[j], back[j], back[i]],
      const Color(0xffdc9238),
      center,
      unlit: true,
    );
  }
  out.add(
    Face3(
      [
        transform(-0.035, -0.17, 0.057),
        transform(0.035, -0.17, 0.057),
        transform(0.035, 0.17, 0.057),
        transform(-0.035, 0.17, 0.057),
      ],
      const Color(0xfffff1ae),
      doubleSided: true,
      unlit: true,
    ),
  );
}

void _star(List<Face3> out, V3 center, double rotation, Color color) {
  final c = math.cos(rotation), s = math.sin(rotation);
  V3 transform(double x, double y, double z) =>
      center + V3(x * c + z * s, y, -x * s + z * c);
  final ring = List.generate(10, (i) {
    final a = math.pi / 2 + i * math.pi / 5;
    final r = i.isEven ? 0.65 : 0.31;
    return transform(math.cos(a) * r, math.sin(a) * r, 0);
  });
  for (var i = 0; i < 10; i++) {
    final j = (i + 1) % 10;
    _face(
      out,
      [ring[i], ring[j], transform(0, 0, 0.22)],
      i.isEven ? color : _tone(color, 0.94),
      center,
      unlit: true,
    );
    _face(
      out,
      [ring[i], ring[j], transform(0, 0, -0.22)],
      _tone(color, 0.87),
      center,
      unlit: true,
    );
  }
}
