import 'dart:math' as math;
import 'dart:typed_data';

import 'geometry.dart';

/// Boundary is deliberately not folded into either inside or outside. Appel's
/// ordinary-point seed requires an interior/exterior decision; a point on a
/// contour needs the corresponding boundary/vertex transition treatment.
enum BoundaryLocation { outside, inside, boundary }

/// Conservative candidate lookup for the unchanged plane/membership tests.
/// Each face uses the same dropped axis and bounds as [locateInFace].
/// Results retain input order by default; commutative queries can opt out.
/// The index never decides whether a face occludes.
class FaceMembershipIndex {
  final List<Face3> _faces;
  final bool preserveOrder;
  late final List<_FaceProjection> _bounds;
  late final List<_MembershipNode?> _roots;

  FaceMembershipIndex(List<Face3> faces, {this.preserveOrder = true})
    : _faces = List<Face3>.unmodifiable(faces) {
    _bounds = [for (final face in _faces) _projection(face)];
    final groups = List.generate(3, (_) => <int>[]);
    for (var i = 0; i < _bounds.length; i++) {
      groups[_bounds[i].drop].add(i);
    }
    _roots = [
      for (final group in groups)
        group.isEmpty ? null : _MembershipNode.build(group, _bounds),
    ];
  }

  List<Face3> candidatesAtPoint(V3 point) =>
      _finite(point) ? _candidates(point, point) : _faces;

  List<Face3> candidatesAlongRay(V3 eye, V3 ray) => [
    for (final i in indicesAlongRay(eye, ray)) _faces[i],
  ];

  /// Candidate positions in the constructor's input list, including separate
  /// positions for repeated face objects. Ordering follows [preserveOrder].
  List<int> indicesAlongRay(V3 eye, V3 ray) {
    final end = eye + ray;
    if (!_finite(eye) || !_finite(ray) || !_finite(end)) {
      return [for (var i = 0; i < _faces.length; i++) i];
    }
    // The existing hit expression is eye + ray * t, with 0 < t < 1.
    // Floating multiplication/addition are monotonic: every retained hit
    // coordinate lies between eye and this COMPUTED end, even when subtraction
    // roundoff makes eye + ray differ from the original target point.
    return _candidateIndices(eye, end);
  }

  List<Face3> _candidates(V3 start, V3 end) => [
    for (final i in _candidateIndices(start, end)) _faces[i],
  ];

  List<int> _candidateIndices(V3 start, V3 end) {
    final indices = <int>[];
    for (var drop = 0; drop < 3; drop++) {
      final root = _roots[drop];
      if (root == null) continue;
      final a = _project(start, drop), b = _project(end, drop);
      root.collect(
        math.min(a.x, b.x),
        math.max(a.x, b.x),
        math.min(a.y, b.y),
        math.max(a.y, b.y),
        indices,
        _bounds,
      );
    }
    // Visibility sums independent sheet contributions, so its callers can
    // avoid ordering this set. Ordered callers retain the original API order.
    if (preserveOrder) indices.sort();
    return indices;
  }
}

class _MembershipNode {
  final double minX, maxX, minY, maxY;
  final List<int>? indices;
  final _MembershipNode? left, right;
  const _MembershipNode(
    this.minX,
    this.maxX,
    this.minY,
    this.maxY,
    this.indices,
    this.left,
    this.right,
  );

  factory _MembershipNode.build(
    List<int> indices,
    List<_FaceProjection> bounds,
  ) {
    var minX = double.infinity, minY = double.infinity;
    var maxX = double.negativeInfinity, maxY = double.negativeInfinity;
    for (final i in indices) {
      final b = bounds[i];
      minX = math.min(minX, b.minX);
      maxX = math.max(maxX, b.maxX);
      minY = math.min(minY, b.minY);
      maxY = math.max(maxY, b.maxY);
    }
    if (indices.length <= 8) {
      return _MembershipNode(minX, maxX, minY, maxY, indices, null, null);
    }
    final splitX = maxX - minX >= maxY - minY;
    double center(_FaceProjection b) =>
        splitX ? b.minX * .5 + b.maxX * .5 : b.minY * .5 + b.maxY * .5;
    indices.sort((a, b) {
      final comparison = center(bounds[a]).compareTo(center(bounds[b]));
      return comparison != 0 ? comparison : a.compareTo(b);
    });
    final middle = indices.length ~/ 2;
    return _MembershipNode(
      minX,
      maxX,
      minY,
      maxY,
      null,
      _MembershipNode.build(indices.sublist(0, middle), bounds),
      _MembershipNode.build(indices.sublist(middle), bounds),
    );
  }

  void collect(
    double x0,
    double x1,
    double y0,
    double y1,
    List<int> result,
    List<_FaceProjection> bounds,
  ) {
    if (!_overlaps(x0, x1, y0, y1)) return;
    if (indices case final leaf?) {
      for (final i in leaf) {
        final b = bounds[i];
        if (x0 <= b.maxX && x1 >= b.minX && y0 <= b.maxY && y1 >= b.minY) {
          result.add(i);
        }
      }
    } else {
      left!.collect(x0, x1, y0, y1, result, bounds);
      right!.collect(x0, x1, y0, y1, result, bounds);
    }
  }

  bool _overlaps(double x0, double x1, double y0, double y1) =>
      x0 <= maxX && x1 >= minX && y0 <= maxY && y1 >= minY;
}

/// Rutledge's crossing-parity test cited in Appel (1967), "Initial measurement".
///
/// [point] must be coplanar with a valid planar [face]. The outer loop may be
/// concave, and [Face3.holes] supplies internal loops. A half-open horizontal ray
/// counts each ordinary crossing once, including a ray through a polygon
/// vertex. Hole orientation does not affect parity; consistent opposite winding
/// is still required by the caller's contour/topology construction.
///
/// No sampling, convex-halfspace approximation, or perturbed test point is used.
/// Orientation signs have an exact dyadic fallback for the represented doubles.
/// This makes the membership decision robust; it does not make upstream
/// ray/plane intersection coordinates exact or validate the face topology.
BoundaryLocation locateInFace(V3 point, Face3 face) {
  if (!_finite(point)) {
    throw ArgumentError.value(point, 'point', 'Must be finite');
  }
  final projected = _projection(face);
  final p = _project(point, projected.drop);
  if (_outsideBounds(p, projected)) {
    return BoundaryLocation.outside;
  }
  var parity = false;
  for (final boundary in projected.boundaries) {
    var a = boundary.last;
    for (final b in boundary) {
      // Strict rejection retains endpoint and horizontal-boundary cases.
      if (_edgeMissesRay(a, b, p)) {
        a = b;
        continue;
      }
      final crossing = _pointCrossing(a, b, p);
      if (crossing == _RayCrossing.boundary) return BoundaryLocation.boundary;
      if (crossing == _RayCrossing.crosses) parity = !parity;
      a = b;
    }
  }
  return parity ? BoundaryLocation.inside : BoundaryLocation.outside;
}

/// Classify the one-sided symbolic limit `point + epsilon * direction`, for
/// sufficiently small positive epsilon, without choosing a sample distance.
///
/// [point] is coplanar with the face and [direction] is tangent to its plane.
/// Each orientation is affine in epsilon: use its constant sign, or its
/// derivative when the constant is exactly zero. The same lexicographic rule
/// applies to the half-open ray/vertex comparisons. A path that remains on a
/// boundary segment returns [BoundaryLocation.boundary] explicitly.
BoundaryLocation locateInFaceLimit(V3 point, V3 direction, Face3 face) {
  if (!_finite(point) || !_finite(direction)) {
    throw ArgumentError('The point and direction must be finite');
  }
  final projected = _projection(face);
  final p = _project(point, projected.drop);
  final d = _project(direction, projected.drop);
  if (_outsideLimitBounds(p, d, projected)) {
    return BoundaryLocation.outside;
  }
  var parity = false;
  for (final boundary in projected.boundaries) {
    var a = boundary.last;
    for (final b in boundary) {
      // Equality uses the direction sign, never a sampled epsilon.
      final aY = _limitCompare(p.y, d.y, a.y);
      final bY = _limitCompare(p.y, d.y, b.y);
      if (_edgeMissesLimitRay(a, b, p, d, aY, bY)) {
        a = b;
        continue;
      }
      final crossing = _limitCrossing(a, b, p, d, aY, bY);
      if (crossing == _RayCrossing.boundary) return BoundaryLocation.boundary;
      if (crossing == _RayCrossing.crosses) parity = !parity;
      a = b;
    }
  }
  return parity ? BoundaryLocation.inside : BoundaryLocation.outside;
}

enum _RayCrossing { none, crosses, boundary }

bool _outsideBounds(_Point2 p, _FaceProjection bounds) =>
    p.x < bounds.minX ||
    p.x > bounds.maxX ||
    p.y < bounds.minY ||
    p.y > bounds.maxY;

bool _outsideLimitBounds(_Point2 p, _Point2 d, _FaceProjection bounds) =>
    _limitCompare(p.x, d.x, bounds.minX) < 0 ||
    _limitCompare(p.x, d.x, bounds.maxX) > 0 ||
    _limitCompare(p.y, d.y, bounds.minY) < 0 ||
    _limitCompare(p.y, d.y, bounds.maxY) > 0;

_RayCrossing _pointCrossing(_Point2 a, _Point2 b, _Point2 p) {
  final side = _orientation(a, b, p);
  if (side == 0 && _withinSegmentBounds(a, b, p)) {
    return _RayCrossing.boundary;
  }
  return _crossesRight(a, b, a.y > p.y, b.y > p.y, side);
}

bool _edgeMissesRay(_Point2 a, _Point2 b, _Point2 p) =>
    (p.y < a.y && p.y < b.y) ||
    (p.y > a.y && p.y > b.y) ||
    (p.x > a.x && p.x > b.x);

bool _withinSegmentBounds(_Point2 a, _Point2 b, _Point2 p) =>
    p.x >= math.min(a.x, b.x) &&
    p.x <= math.max(a.x, b.x) &&
    p.y >= math.min(a.y, b.y) &&
    p.y <= math.max(a.y, b.y);

_RayCrossing _limitCrossing(
  _Point2 a,
  _Point2 b,
  _Point2 p,
  _Point2 d,
  int aY,
  int bY,
) {
  final constant = _orientation(a, b, p);
  final derivative = constant == 0 ? _directionOrientation(a, b, d) : 0;
  final side = constant != 0 ? constant : derivative;
  if (constant == 0 &&
      derivative == 0 &&
      _withinLimitSegmentBounds(a, b, p, d)) {
    return _RayCrossing.boundary;
  }
  return _crossesRight(a, b, aY < 0, bY < 0, side);
}

bool _edgeMissesLimitRay(
  _Point2 a,
  _Point2 b,
  _Point2 p,
  _Point2 d,
  int aY,
  int bY,
) =>
    (aY < 0 && bY < 0) ||
    (aY > 0 && bY > 0) ||
    (_limitCompare(p.x, d.x, a.x) > 0 && _limitCompare(p.x, d.x, b.x) > 0);

bool _withinLimitSegmentBounds(_Point2 a, _Point2 b, _Point2 p, _Point2 d) =>
    _limitCompare(p.x, d.x, math.min(a.x, b.x)) >= 0 &&
    _limitCompare(p.x, d.x, math.max(a.x, b.x)) <= 0 &&
    _limitCompare(p.y, d.y, math.min(a.y, b.y)) >= 0 &&
    _limitCompare(p.y, d.y, math.max(a.y, b.y)) <= 0;

_RayCrossing _crossesRight(
  _Point2 a,
  _Point2 b,
  bool aAbove,
  bool bAbove,
  int side,
) {
  // Half-open endpoints count shared vertices once; horizontal edges do not count.
  if (aAbove != bAbove) {
    final crossesToRight = b.y > a.y ? side > 0 : side < 0;
    if (crossesToRight) return _RayCrossing.crosses;
  }
  return _RayCrossing.none;
}

int _limitCompare(double value, double derivative, double boundary) {
  if (value < boundary) return -1;
  if (value > boundary) return 1;
  if (derivative < 0) return -1;
  if (derivative > 0) return 1;
  return 0;
}

bool _finite(V3 p) => p.x.isFinite && p.y.isFinite && p.z.isFinite;

class _Point2 {
  final double x, y;
  const _Point2(this.x, this.y);
}

class _FaceProjection {
  final int drop;
  final List<List<_Point2>> boundaries;
  final double minX, maxX, minY, maxY;

  _FaceProjection._(
    this.drop,
    this.boundaries,
    this.minX,
    this.maxX,
    this.minY,
    this.maxY,
  );

  factory _FaceProjection(Face3 face, int drop) {
    final boundaries = [
      for (final loop in face.boundaries)
        [for (final p in loop) _project(p, drop)],
    ];
    var minX = boundaries.first.first.x, maxX = minX;
    var minY = boundaries.first.first.y, maxY = minY;
    // Include every loop: the early rejection is conservative even before a
    // caller establishes the stronger valid-hole placement contract.
    for (final loop in boundaries) {
      for (final p in loop) {
        minX = math.min(minX, p.x);
        maxX = math.max(maxX, p.x);
        minY = math.min(minY, p.y);
        maxY = math.max(maxY, p.y);
      }
    }
    return _FaceProjection._(drop, boundaries, minX, maxX, minY, maxY);
  }
}

// Membership still performs the same exact-sign parity test. Only immutable
// face validation and the camera-independent 2D boundary projection are reused.
final _projections = Expando<_FaceProjection>('face boundary projection');

_FaceProjection _projection(Face3 face) {
  final cached = _projections[face];
  if (cached != null) return cached;
  if (face.vertices.length < 3) {
    throw ArgumentError.value(face, 'face', 'A face needs an outer boundary');
  }
  for (final boundary in face.boundaries) {
    if (boundary.length < 3 || boundary.any((p) => !_finite(p))) {
      throw ArgumentError.value(
        face,
        'face',
        'Boundary vertices must be finite',
      );
    }
  }
  return _projections[face] = _FaceProjection(face, _projectionAxis(face));
}

_Point2 _project(V3 p, int drop) => switch (drop) {
  0 => _Point2(p.y, p.z),
  1 => _Point2(p.x, p.z),
  _ => _Point2(p.x, p.y),
};

int _projectionAxis(Face3 face) {
  final n = face.normal;
  if (_finite(n) && math.max(n.x.abs(), math.max(n.y.abs(), n.z.abs())) > 0) {
    if (n.x.abs() >= n.y.abs() && n.x.abs() >= n.z.abs()) return 0;
    if (n.y.abs() >= n.z.abs()) return 1;
    return 2;
  }
  // Avoid assuming the first three vertices are noncollinear. Exact projected
  // orientations also recover a projection when a floating normal underflows.
  final origin = face.vertices.first;
  for (var i = 1; i + 1 < face.vertices.length; i++) {
    for (final drop in [2, 1, 0]) {
      if (_orientation(
            _project(origin, drop),
            _project(face.vertices[i], drop),
            _project(face.vertices[i + 1], drop),
          ) !=
          0) {
        return drop;
      }
    }
  }
  throw ArgumentError.value(face, 'face', 'The outer boundary is collinear');
}

int _orientation(_Point2 a, _Point2 b, _Point2 p) {
  if ((p.x == a.x && p.y == a.y) || (p.x == b.x && p.y == b.y)) return 0;
  // For axis-aligned edges the exact determinant sign is a product of two
  // comparison signs. This avoids BigInt work on horizontal/vertical boundary
  // contacts without introducing subtraction, underflow, or an epsilon.
  if (a.x == b.x) return _compare(a.x, p.x) * _compare(b.y, a.y);
  if (a.y == b.y) return _compare(b.x, a.x) * _compare(p.y, a.y);
  final left = (a.x - p.x) * (b.y - p.y);
  final right = (a.y - p.y) * (b.x - p.x);
  final filtered = _filteredDeterminantSign(left, right);
  if (filtered != null) return filtered;
  final ax = _Dyadic.fromDouble(a.x) - _Dyadic.fromDouble(p.x);
  final ay = _Dyadic.fromDouble(a.y) - _Dyadic.fromDouble(p.y);
  final bx = _Dyadic.fromDouble(b.x) - _Dyadic.fromDouble(p.x);
  final by = _Dyadic.fromDouble(b.y) - _Dyadic.fromDouble(p.y);
  return ((ax * by) - (ay * bx)).mantissa.sign;
}

int _directionOrientation(_Point2 a, _Point2 b, _Point2 direction) {
  if (direction.x == 0 && direction.y == 0) return 0;
  if (a.x == b.x) return -_compare(b.y, a.y) * _compare(direction.x, 0);
  if (a.y == b.y) return _compare(b.x, a.x) * _compare(direction.y, 0);
  final left = (b.x - a.x) * direction.y;
  final right = (b.y - a.y) * direction.x;
  final filtered = _filteredDeterminantSign(left, right);
  if (filtered != null) return filtered;
  final ex = _Dyadic.fromDouble(b.x) - _Dyadic.fromDouble(a.x);
  final ey = _Dyadic.fromDouble(b.y) - _Dyadic.fromDouble(a.y);
  final dx = _Dyadic.fromDouble(direction.x);
  final dy = _Dyadic.fromDouble(direction.y);
  return ((ex * dy) - (ey * dx)).mantissa.sign;
}

int? _filteredDeterminantSign(double left, double right) {
  final det = left - right;
  // Ambiguous signs, underflow and overflow use the exact dyadic fallback.
  final sum = left.abs() + right.abs();
  if (det.isFinite && sum.isFinite && sum > 1e-280 && det.abs() > sum * 1e-14) {
    return det > 0 ? 1 : -1;
  }
  return null;
}

int _compare(double a, double b) => a < b ? -1 : (a > b ? 1 : 0);

/// A finite IEEE-754 value is exactly integer * 2^exponent. BigInt arithmetic
/// keeps determinant signs exact without a coordinate-scale tolerance.
class _Dyadic {
  final BigInt mantissa;
  final int exponent;
  const _Dyadic(this.mantissa, this.exponent);

  factory _Dyadic.fromDouble(double value) {
    final bytes = ByteData(8)..setFloat64(0, value, Endian.big);
    final high = bytes.getUint32(0, Endian.big);
    final low = bytes.getUint32(4, Endian.big);
    final biasedExponent = (high >> 20) & 0x7ff;
    var mantissa = (BigInt.from(high & 0xfffff) << 32) | BigInt.from(low);
    if (biasedExponent != 0) mantissa |= BigInt.one << 52;
    if ((high & 0x80000000) != 0) mantissa = -mantissa;
    return _Dyadic(
      mantissa,
      biasedExponent == 0 ? -1074 : biasedExponent - 1075,
    );
  }

  _Dyadic operator -(_Dyadic other) {
    final common = math.min(exponent, other.exponent);
    return _Dyadic(
      (mantissa << (exponent - common)) -
          (other.mantissa << (other.exponent - common)),
      common,
    );
  }

  _Dyadic operator *(_Dyadic other) =>
      _Dyadic(mantissa * other.mantissa, exponent + other.exponent);
}
