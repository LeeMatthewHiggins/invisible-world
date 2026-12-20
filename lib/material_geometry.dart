import 'dart:math' as math;
import 'geometry.dart';
import 'paper_membership.dart';

/// Input preparation, not a visibility test. Appel's material lines must not
/// pierce a bounded face in their open interior. Decorative compound models
/// are partitioned at those geometric intersections before the paper solver
/// sees them. Every resulting interval is solved by contour propagation.
class MaterialGeometry {
  final List<Face3> faces;
  late final List<_FaceBounds> _bounds;
  late final _BoundsNode? _index;
  MaterialGeometry(this.faces) {
    for (var i = 0; i < faces.length; i++) {
      validatePlanarFace(faces[i], index: i);
    }
    _bounds = [
      for (final face in faces) _cachedBounds[face] ??= _FaceBounds(face),
    ];
    _index = _bounds.length <= 8
        ? null
        : _BoundsNode.build([
            for (var i = 0; i < _bounds.length; i++) i,
          ], _bounds);
  }

  List<double> cuts(V3 a, V3 b) {
    final result = <double>[0, 1];
    final lo = V3(math.min(a.x, b.x), math.min(a.y, b.y), math.min(a.z, b.z));
    final hi = V3(math.max(a.x, b.x), math.max(a.y, b.y), math.max(a.z, b.z));
    final candidates = _cutCandidates(lo, hi);
    for (final i in candidates) {
      final bound = _bounds[i];
      if (!bound.overlaps(lo, hi)) continue;
      final t = _piercingParameter(bound, a, b);
      if (t != null) result.add(t);
    }
    result.sort();
    final unique = <double>[];
    for (final t in result) {
      if (unique.isEmpty || t != unique.last) unique.add(t);
    }
    return unique;
  }

  List<int> _cutCandidates(V3 lo, V3 hi) {
    final candidates = <int>[];
    if (_index case final index?) {
      index.collect(lo, hi, candidates);
      // Spatial traversal is only a conservative broad phase. Restore the
      // original face order before the unchanged exact cut calculation.
      candidates.sort();
    } else {
      for (var i = 0; i < _bounds.length; i++) {
        candidates.add(i);
      }
    }
    return candidates;
  }

  static double? _piercingParameter(_FaceBounds bound, V3 a, V3 b) {
    final face = bound.face, n = bound.normal, o = face.vertices.first;
    final da = n.dot(a - o), db = n.dot(b - o);
    // Coplanar lines and contacts at endpoints do not pierce a face.
    if (da.abs() <= bound.roundoff ||
        db.abs() <= bound.roundoff ||
        da.sign == db.sign) {
      return null;
    }
    final t = da / (da - db);
    if (t <= 0 || t >= 1) return null;
    final hit = a + (b - a) * t;
    return locateInFace(hit, face) != BoundaryLocation.outside ? t : null;
  }
}

/// A balanced broad-phase tree over the existing roundoff-expanded boxes.
/// Node limits are extrema of the exact doubles used by _FaceBounds.overlaps;
/// no new geometric tolerance or rounding rule enters the cut calculation.
class _BoundsNode {
  final V3 lo, hi;
  final List<int>? indices;
  final _BoundsNode? left, right;
  const _BoundsNode(this.lo, this.hi, this.indices, this.left, this.right);

  factory _BoundsNode.build(List<int> indices, List<_FaceBounds> bounds) {
    var minX = double.infinity, minY = double.infinity, minZ = double.infinity;
    var maxX = double.negativeInfinity,
        maxY = double.negativeInfinity,
        maxZ = double.negativeInfinity;
    for (final i in indices) {
      final b = bounds[i], r = b.roundoff;
      minX = math.min(minX, b.lo.x - r);
      minY = math.min(minY, b.lo.y - r);
      minZ = math.min(minZ, b.lo.z - r);
      maxX = math.max(maxX, b.hi.x + r);
      maxY = math.max(maxY, b.hi.y + r);
      maxZ = math.max(maxZ, b.hi.z + r);
    }
    final lo = V3(minX, minY, minZ), hi = V3(maxX, maxY, maxZ);
    if (indices.length <= 8) {
      return _BoundsNode(lo, hi, indices, null, null);
    }
    final width = maxX - minX, height = maxY - minY, depth = maxZ - minZ;
    final axis = width >= height && width >= depth
        ? 0
        : height >= depth
        ? 1
        : 2;
    double center(_FaceBounds b) => switch (axis) {
      // Halving before addition prevents finite endpoint sums overflowing.
      // These centers only choose a balanced partition; they never reject.
      0 => b.lo.x * .5 + b.hi.x * .5,
      1 => b.lo.y * .5 + b.hi.y * .5,
      _ => b.lo.z * .5 + b.hi.z * .5,
    };
    indices.sort((a, b) {
      final comparison = center(bounds[a]).compareTo(center(bounds[b]));
      return comparison != 0 ? comparison : a.compareTo(b);
    });
    final middle = indices.length ~/ 2;
    return _BoundsNode(
      lo,
      hi,
      null,
      _BoundsNode.build(indices.sublist(0, middle), bounds),
      _BoundsNode.build(indices.sublist(middle), bounds),
    );
  }

  void collect(V3 a, V3 b, List<int> result) {
    if (!(a.x <= hi.x &&
        b.x >= lo.x &&
        a.y <= hi.y &&
        b.y >= lo.y &&
        a.z <= hi.z &&
        b.z >= lo.z)) {
      return;
    }
    if (indices case final leaf?) {
      result.addAll(leaf);
    } else {
      left!.collect(a, b, result);
      right!.collect(a, b, result);
    }
  }
}

// Face3 owns immutable copies of its boundaries, so these weak caches remain
// valid for its lifetime without retaining removed/animated scene geometry.
final _validatedFaces = Expando<bool>('validated planar face');
final _faceRoundoffs = Expando<double>('face coordinate roundoff');
final _cachedBounds = Expando<_FaceBounds>('material face bounds');

/// Reject warped input instead of silently assigning it an arbitrary plane.
/// Tolerance is a roundoff allowance relative to the coordinates, not a
/// geometric gap or visibility bias. The old cliff residual was >0.08 units.
void validatePlanarFace(Face3 face, {int? index}) {
  if (_validatedFaces[face] == true) return;
  if (face.vertices.length < 3 || face.normal.length == 0) {
    throw ArgumentError('Degenerate face $index');
  }
  final n = face.normal, o = face.vertices.first;
  final tolerance = faceRoundoff(face);
  for (final loop in face.boundaries) {
    _validateBoundary(loop, n, o, tolerance, face, index);
  }
  _validatedFaces[face] = true;
}

void _validateBoundary(
  List<V3> loop,
  V3 normal,
  V3 origin,
  double tolerance,
  Face3 face,
  int? index,
) {
  if (loop.length < 3) throw ArgumentError('Invalid boundary on face $index');
  for (final p in loop) {
    if (!p.x.isFinite ||
        !p.y.isFinite ||
        !p.z.isFinite ||
        (normal.dot(p - origin)).abs() > tolerance) {
      throw ArgumentError(
        'Nonplanar/nonfinite face $index (${face.tag}); residual ${normal.dot(p - origin)}',
      );
    }
  }
}

double faceRoundoff(Face3 face) {
  final cached = _faceRoundoffs[face];
  if (cached != null) return cached;
  var scale = 1.0;
  for (final loop in face.boundaries) {
    for (final p in loop) {
      scale = math.max(
        scale,
        math.max(p.x.abs(), math.max(p.y.abs(), p.z.abs())),
      );
    }
  }
  return _faceRoundoffs[face] = scale * 128 * 2.220446049250313e-16;
}

class _FaceBounds {
  final Face3 face;
  final V3 normal, lo, hi;
  final double roundoff;
  _FaceBounds(this.face)
    : normal = face.normal,
      roundoff = faceRoundoff(face),
      lo = V3(
        face.vertices.map((v) => v.x).reduce(math.min),
        face.vertices.map((v) => v.y).reduce(math.min),
        face.vertices.map((v) => v.z).reduce(math.min),
      ),
      hi = V3(
        face.vertices.map((v) => v.x).reduce(math.max),
        face.vertices.map((v) => v.y).reduce(math.max),
        face.vertices.map((v) => v.z).reduce(math.max),
      );
  bool overlaps(V3 a, V3 b) =>
      a.x <= hi.x + roundoff &&
      b.x >= lo.x - roundoff &&
      a.y <= hi.y + roundoff &&
      b.y >= lo.y - roundoff &&
      a.z <= hi.z + roundoff &&
      b.z >= lo.z - roundoff;
}
