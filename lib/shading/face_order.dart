import 'dart:math' as math;
import '../geometry.dart';

/// A piece of an original face. Cut edges belong only to shaded presentation;
/// they never enter the material topology or Appel's QI contour propagation.
class ShadedFragment {
  final Face3 source;
  final List<List<V3>> loops;
  ShadedFragment(this.source, this.loops);
}

/// Back-to-front polygon painting with geometric splitting, not mean depth.
///
/// This BSP is an addition for filled surfaces, not part of Appel's 1967
/// hidden-line algorithm. Each node separates space by an original face plane.
/// Faces crossing that plane are cut into both half-spaces. Visiting the far
/// half, the plane, then the near half gives a valid order even when the
/// unsplit faces intersect or have cyclic overlap. No depth buffer is used.
List<ShadedFragment> orderShadedFaces(List<Face3> faces, V3 eye) =>
    ShadedFaceOrdering().order(faces, eye);

/// Reuses a partition only for an identical prefix of immutable source faces.
/// Animated geometry is routed through it afresh, so movement cannot reuse
/// stale cuts. Camera changes only affect traversal, not cached geometry.
class ShadedFaceOrdering {
  List<Face3> _previous = const [];
  int _cachedCount = 0;
  _Node? _cached;

  List<ShadedFragment> order(List<Face3> faces, V3 eye) {
    var common = 0;
    while (common < faces.length &&
        common < _previous.length &&
        identical(faces[common], _previous[common])) {
      common++;
    }
    if (common != _cachedCount) {
      _cachedCount = common;
      _cached = _build([
        for (final face in faces.take(common))
          ShadedFragment(face, face.boundaries),
      ]);
    }
    _previous = List.of(faces);
    final output = <ShadedFragment>[];
    void visit(_Node? node, List<ShadedFragment> moving) {
      if (node == null) {
        node = _build(moving);
        moving = const [];
      }
      if (node == null) return;
      final parts = _partition(moving, node.plane);
      final eyeInFront = node.plane.distance(eye) >= 0;
      visit(
        eyeInFront ? node.back : node.front,
        eyeInFront ? parts.back : parts.front,
      );
      output.addAll(node.coplanar);
      output.addAll(parts.coplanar);
      visit(
        eyeInFront ? node.front : node.back,
        eyeInFront ? parts.front : parts.back,
      );
    }

    visit(_cached, [
      for (final face in faces.skip(_cachedCount))
        ShadedFragment(face, face.boundaries),
    ]);
    return output;
  }
}

class _Node {
  final _Plane plane;
  final List<ShadedFragment> coplanar;
  final _Node? front, back;
  _Node(this.plane, this.coplanar, this.front, this.back);
}

_Node? _build(List<ShadedFragment> fragments) {
  if (fragments.isEmpty) return null;
  final plane = _choosePlane(fragments);
  final parts = _partition(fragments, plane);
  return _Node(plane, parts.coplanar, _build(parts.front), _build(parts.back));
}

({
  List<ShadedFragment> front,
  List<ShadedFragment> back,
  List<ShadedFragment> coplanar,
})
_partition(List<ShadedFragment> fragments, _Plane plane) {
  final front = <ShadedFragment>[], back = <ShadedFragment>[];
  final coplanar = <ShadedFragment>[];
  for (final fragment in fragments) {
    switch (plane.classify(fragment)) {
      case _Side.front:
        front.add(fragment);
      case _Side.back:
        back.add(fragment);
      case _Side.coplanar:
        coplanar.add(fragment);
      case _Side.spanning:
        final pieces = plane.split(fragment);
        if (pieces.$1 != null) front.add(pieces.$1!);
        if (pieces.$2 != null) back.add(pieces.$2!);
    }
  }
  return (front: front, back: back, coplanar: coplanar);
}

enum _Side { coplanar, front, back, spanning }

class _Plane {
  final V3 normal, anchor;
  _Plane(Face3 face) : normal = face.normal, anchor = face.vertices.first;
  double distance(V3 p) => normal.dot(p - anchor);

  // World-space roundoff allowance, scaled to the subtraction/dot product.
  // Deliberately much smaller than the facade offsets and near-coincident
  // surface fixtures; this is not a modelling tolerance or depth bias.
  double tolerance(V3 p) {
    final d = p - anchor;
    return 32 * 2.220446049250313e-16 * (1 + d.x.abs() + d.y.abs() + d.z.abs());
  }

  _Side classify(ShadedFragment fragment) {
    var front = false, back = false;
    for (final loop in fragment.loops) {
      for (final p in loop) {
        final d = distance(p), epsilon = tolerance(p);
        front |= d > epsilon;
        back |= d < -epsilon;
        if (front && back) return _Side.spanning;
      }
    }
    return front
        ? _Side.front
        : back
        ? _Side.back
        : _Side.coplanar;
  }

  (ShadedFragment?, ShadedFragment?) split(ShadedFragment fragment) {
    final front = <List<V3>>[], back = <List<V3>>[];
    for (final loop in fragment.loops) {
      final positive = <V3>[], negative = <V3>[];
      var a = loop.last;
      var da = distance(a);
      if (da.abs() <= tolerance(a)) da = 0;
      for (final b in loop) {
        var db = distance(b);
        if (db.abs() <= tolerance(b)) db = 0;
        if ((da < 0 && db > 0) || (da > 0 && db < 0)) {
          final cut = a + (b - a) * (da / (da - db));
          positive.add(cut);
          negative.add(cut);
        }
        if (db >= 0) positive.add(b);
        if (db <= 0) negative.add(b);
        a = b;
        da = db;
      }
      if (_hasArea(positive, fragment.source.normal)) front.add(positive);
      if (_hasArea(negative, fragment.source.normal)) back.add(negative);
    }
    // All rings use the same half-space clip and even-odd fill. This preserves
    // holes and concave rings, including disconnected pieces joined by a
    // zero-area bridge along the cutting plane; no triangle fan is introduced.
    return (
      front.isEmpty ? null : ShadedFragment(fragment.source, front),
      back.isEmpty ? null : ShadedFragment(fragment.source, back),
    );
  }
}

bool _hasArea(List<V3> loop, V3 normal) {
  if (loop.length < 3) return false;
  var area = 0.0;
  for (var i = 1; i + 1 < loop.length; i++) {
    area += (loop[i] - loop.first).cross(loop[i + 1] - loop.first).dot(normal);
  }
  return area != 0;
}

_Plane _choosePlane(List<ShadedFragment> fragments) {
  // A bounded sample keeps setup inexpensive. Prefer few cuts and reasonably
  // balanced halves; the heuristic changes cost, never visibility correctness.
  final candidates = math.min(12, fragments.length);
  var best = _Plane(fragments.first.source), bestScore = double.infinity;
  for (var i = 0; i < candidates; i++) {
    final plane = _Plane(fragments[i * fragments.length ~/ candidates].source);
    var front = 0, back = 0, spanning = 0;
    for (final fragment in fragments) {
      switch (plane.classify(fragment)) {
        case _Side.front:
          front++;
        case _Side.back:
          back++;
        case _Side.spanning:
          spanning++;
        case _Side.coplanar:
          break;
      }
    }
    final score = spanning * 8 + (front - back).abs();
    if (score < bestScore) {
      best = plane;
      bestScore = score.toDouble();
    }
  }
  return best;
}
