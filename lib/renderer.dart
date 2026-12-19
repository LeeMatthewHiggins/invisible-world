import 'dart:math' as math;
import 'dart:ui';

import 'geometry.dart';
import 'material_geometry.dart';
import 'paper_membership.dart';

/// A constant-visibility part of an edge, parametrized in world space.
class QiSpan {
  final double start, end;
  final int count;
  const QiSpan(this.start, this.end, this.count);
}

/// A signed change at a contour crossing behind the occluding contour.
class QiCrossing {
  final double t;
  final int change;
  const QiCrossing(this.t, this.change);
}

class QiTrace {
  final int seed;
  final List<QiCrossing> crossings;
  final List<QiSpan> spans;
  final bool reusedEndpoint;
  final int cornerReseeds;
  final int cornerCorrections;
  final int endpointCorrection;
  const QiTrace(
    this.seed,
    this.crossings,
    this.spans,
    this.reusedEndpoint, {
    this.cornerReseeds = 0,
    this.cornerCorrections = 0,
    this.endpointCorrection = 0,
  });
}

/// Appel's edge-coherent QI construction for planar oriented boundaries.
/// Rutledge parity handles concavity and holes. Seed once on an ordinary
/// interval, then propagate depth-tested contour crossings using Figure 5's
/// preceding point, projection and vorticity. Endpoint transfer uses symbolic
/// incident-face limits: Figure 6's cases, generalized to multi-face vertices.
/// MaterialGeometry prepares piercing compound-art edges before this solver.
/// See audit/PAPER_PROOF.md for hypotheses, derived extensions and numerical
/// limits; this is not a claim of a recovered historical Fortran program.
class QuantitativeVisibility {
  final List<Face3> faces;
  final V3 eye;
  final List<_Contour> _contours = [];
  final List<Face3> _front = [];
  final Map<String, _EndpointState> _endpointCounts = {};
  final Map<String, List<_OrientedEdge>> _adjacency = {};
  final Map<String, Set<Face3>> _vertexFaces = {};
  final Map<String, int> _cornerOffsets = {};
  final Map<Face3, int> _surfaceIds = {};
  final Map<String, List<Face3>> _contacts = {};
  final Set<String> _singularVertices = {};
  final Map<String, bool> _vertexContourRays = {};
  final bool useContourBounds;
  final bool useFaceBounds;
  late final FaceMembershipIndex _membershipIndex = FaceMembershipIndex(
    _front,
    preserveOrder: false,
  );
  late final List<_SeedFace> _seedFaces = [
    for (final face in _front) _SeedFace(face, eye, _surfaceIds[face]!),
  ];
  late final _ContourPlaneBounds? _contourBounds =
      useContourBounds && _contours.length > 24
      ? _ContourPlaneBounds.build(_contours)
      : null;

  QuantitativeVisibility(
    this.faces,
    this.eye, {
    this.useContourBounds = true,
    this.useFaceBounds = true,
  }) {
    final adjacency = _adjacency;
    for (final face in faces) {
      validatePlanarFace(face);
      _surfaceIds[face] = _surfaceIds.length;
      final front = face.normal.dot(eye - face.vertices.first) > 0;
      if (front) _front.add(face);
      for (final loop in face.boundaries) {
        for (var i = 0; i < loop.length; i++) {
          final a = loop[i];
          final b = loop[(i + 1) % loop.length];
          _vertexFaces.putIfAbsent(_vertexKey(a), () => {}).add(face);
          adjacency
              .putIfAbsent(_edgeKey(a, b), () => [])
              .add(_OrientedEdge(a, b, face, front));
        }
      }
    }
    // Surface identity comes from connected coplanar topology, never rounded
    // plane coefficients. Distinct near-coincident sheets remain distinct.
    final parent = List<int>.generate(faces.length, (i) => i);
    int root(int i) {
      while (parent[i] != i) {
        parent[i] = parent[parent[i]];
        i = parent[i];
      }
      return i;
    }

    for (final edges in adjacency.values) {
      if (edges.length != 2) continue;
      final a = edges[0].face, b = edges[1].face;
      if ((a.normal - b.normal).length > 1e-12) continue;
      if (b.vertices.any(
        (p) =>
            a.normal.dot(p - a.vertices.first).abs() >
            math.max(faceRoundoff(a), faceRoundoff(b)),
      )) {
        continue;
      }
      parent[root(_surfaceIds[b]!)] = root(_surfaceIds[a]!);
    }
    for (final f in faces) {
      _surfaceIds[f] = root(_surfaceIds[f]!);
    }
    for (final edges in adjacency.values) {
      final front = edges.where((e) => e.front).toList();
      final contour = front.length == 1;
      if (edges.length == 2 && contour) {
        final side = edges[0].face.normal.dot(
          edges[1].face.normal.cross(edges[1].b - edges[1].a),
        );
        if (side > 1e-7) _cornerOffsets[_edgeKey(edges[0].a, edges[0].b)] = 1;
      }
      // Two visible adjacent faces meet at a material edge, not a contour.
      if (!contour) continue;
      final e = front.first;
      final normal = (e.a - eye).cross(e.b - eye);
      if (normal.length < 1e-10) continue;
      _contours.add(_Contour(e.a, e.b, normal.normalized, e.face, eye));
      _singularVertices.add(_vertexKey(e.a));
      _singularVertices.add(_vertexKey(e.b));
    }
  }

  int get contourCount => _contours.length;

  Iterable<_Contour> _eventCandidates(V3 a, V3 b) {
    final bounds = _contourBounds;
    if (bounds == null || !_finiteVector(a) || !_finiteVector(b)) {
      return _contours;
    }
    final result = <_Contour>[];
    bounds.segmentCandidates(a, b, result);
    // Each event is evaluated independently; the existing crossing-time sort
    // defines propagation order. Sorting candidates adds no information.
    return result;
  }

  Iterable<_Contour> _rayCandidates(V3 ray) {
    final bounds = _contourBounds;
    if (bounds == null || !_finiteVector(ray)) return _contours;
    final result = <_Contour>[];
    bounds.rayCandidates(ray, result);
    // This is an existence query, independent of candidate traversal order.
    return result;
  }

  /// Figure 6's local QI contribution: an internal corner that is a contour.
  int cornerOffset(V3 a, V3 b) => _cornerOffsets[_edgeKey(a, b)] ?? 0;

  int _localCount(V3 point, Iterable<Face3> candidates) {
    final sheets = <int>{};
    final ray = point - eye;
    for (final face in candidates) {
      final n = face.normal, o = face.vertices.first;
      if (n.dot(eye - o) <= 0 || n.dot(point - o) >= -faceRoundoff(face)) {
        continue;
      }
      final denominator = n.dot(ray);
      if (denominator == 0) continue;
      final depth = n.dot(o - eye) / denominator;
      if (depth <= 0 || depth >= 1) continue;
      if (locateInFace(eye + ray * depth, face) != BoundaryLocation.outside) {
        sheets.add(_surfaceIds[face]!);
      }
    }
    return sheets.length;
  }

  // Figure 5, in the order printed in the paper: preceding point K, its
  // eye-ray intersection J with the contour face, then implied vorticity.
  int _crossingChange(
    V3 a,
    V3 direction,
    double directionLength,
    double t,
    _Contour contour,
  ) {
    final step = math.min(t * .5, 1e-5 / directionLength);
    final k = a + direction * (t - step);
    final n = contour.face.normal;
    final ray = k - eye;
    final denominator = n.dot(ray);
    if (denominator == 0) {
      throw StateError('Figure 5 projection is parallel to its surface');
    }
    final j = eye + ray * (n.dot(contour.a - eye) / denominator);
    final sense = (contour.b - contour.a).cross(j - contour.a).dot(n);
    return sense > 0
        ? -1
        : sense < 0
        ? 1
        : 0;
  }

  // QI's one-sided limit at a material vertex. Only surfaces incident to
  // that vertex can change their contribution when a boundary turns there.
  // The symbolic face-plane projection avoids choosing a sample epsilon.
  int _vertexLimit(V3 vertex, V3 direction) {
    final contacts = _contacts.putIfAbsent(
      _vertexKey(vertex),
      () => [
        for (final f
            in useFaceBounds
                ? _membershipIndex.candidatesAtPoint(vertex)
                : _front)
          if (f.normal.dot(vertex - f.vertices.first).abs() <=
                  faceRoundoff(f) &&
              locateInFace(vertex, f) != BoundaryLocation.outside)
            f,
      ],
    );
    final sheets = <int>{};
    for (final f in contacts) {
      final n = f.normal;
      final side = n.dot(direction);
      if (side >= -faceRoundoff(f)) continue;
      final ray = vertex - eye;
      final projectedDirection = direction - ray * (side / n.dot(ray));
      if (locateInFaceLimit(vertex, projectedDirection, f) !=
          BoundaryLocation.outside) {
        sheets.add(_surfaceIds[f]!);
      }
    }
    return sheets.length;
  }

  bool _sharesBoundary(String incoming, String outgoing) {
    final before = _adjacency[incoming], after = _adjacency[outgoing];
    if (before == null || after == null) return false;
    return before.any((a) => after.any((b) => identical(a.face, b.face)));
  }

  /// QI at an ordinary point; returns null on a contour ray so the caller can
  /// choose an outgoing-edge limit instead of treating a boundary as ordinary.
  int? _pointCount(V3 point, {bool includeBoundary = false}) {
    final sheets = <int>{};
    final ray = point - eye;
    final indices = useFaceBounds
        ? _membershipIndex.indicesAlongRay(eye, ray)
        : Iterable<int>.generate(_front.length);
    for (final index in indices) {
      final data = _seedFaces[index];
      // Same operation order as n.dot(point-o), without allocating a temporary
      // vector for every candidate face.
      final side =
          data.nx * (point.x - data.ox) +
          data.ny * (point.y - data.oy) +
          data.nz * (point.z - data.oz);
      if (side >= -data.roundoff) continue;
      final denominator = data.nx * ray.x + data.ny * ray.y + data.nz * ray.z;
      if (denominator == 0) continue;
      final depth = data.numerator / denominator;
      if (depth <= 0 || depth >= 1) continue;
      final where = locateInFace(eye + ray * depth, data.face);
      if (where == BoundaryLocation.outside) continue;
      if (where == BoundaryLocation.boundary &&
          !includeBoundary &&
          _onContourRay(point)) {
        return null;
      }
      sheets.add(data.surface);
    }
    return sheets.length;
  }

  bool _onContourRay(V3 point) {
    final ray = point - eye;
    for (final edge in _rayCandidates(ray)) {
      if (edge.plane.dot(ray).abs() > 1e-7) continue;
      final d = edge.direction;
      final cross = ray.cross(d);
      final den = cross.dot(cross);
      if (den < 1e-12) continue;
      final c = edge.fromEye;
      final u = c.cross(ray).dot(cross) / den;
      final depth = edge.fromEyeCrossDirection.dot(cross) / den;
      if (u >= -1e-7 && u <= 1 + 1e-7 && depth > 0 && depth < 1 - 1e-7) {
        return true;
      }
    }
    return false;
  }

  int _seedCount(V3 point) {
    // A genuinely coincident projected contour is a singular configuration.
    // Use the closed-face boundary convention explicitly; no spatial jitter,
    // minimum-of-samples rule, or temporal smoothing is used.
    // The ordinary query and its boundary fallback both end in this same
    // count. Asking for discarded boundary metadata first repeated the entire
    // measurement for singular seeds and scanned contours unnecessarily.
    return _pointCount(point, includeBoundary: true)!;
  }

  QiTrace trace(V3 a, V3 b, {bool reuseEndpoint = true}) {
    final direction = b - a;
    final directionLength = direction.length;
    final aFromEye = a - eye, bFromEye = b - eye;
    final rawEvents = <QiCrossing>[];
    final cornerTimes = <double>[];
    final rawContours = <({double t, _Contour contour, double u})>[];
    for (final contour in _eventCandidates(aFromEye, bFromEye)) {
      final da = contour.plane.dot(aFromEye);
      final db = contour.plane.dot(bFromEye);
      // Same-side finite endpoints cannot yield 0 < da/(da-db) < 1.
      // Avoid that division for broad-phase false positives; retain the
      // original path for nonfinite/indeterminate dot products.
      if (((da >= 0 && db >= 0) || (da <= 0 && db <= 0)) &&
          da.isFinite &&
          db.isFinite) {
        continue;
      }
      final denominator = da - db;
      if (denominator == 0) continue;
      final t = da / denominator;
      if (t <= 0 || t >= 1) continue;
      final point = a + direction * t;
      final ray = point - eye;
      final edge = contour.direction;
      final cross = ray.cross(edge);
      final den = cross.dot(cross);
      if (den < 1e-12) continue;
      final c = contour.fromEye;
      final u = c.cross(ray).dot(cross) / den;
      final depth = contour.fromEyeCrossDirection.dot(cross) / den;
      if (u < -1e-8 || u > 1 + 1e-8) continue;
      if (depth <= 1e-7 || depth >= 1 - 1e-7) continue;
      if (u.abs() < 1e-7 || (1 - u).abs() < 1e-7) cornerTimes.add(t);
      rawEvents.add(
        QiCrossing(
          t,
          _crossingChange(a, direction, directionLength, t, contour),
        ),
      );
      rawContours.add((t: t, contour: contour, u: u));
    }
    rawEvents.sort((a, b) => a.t.compareTo(b.t));
    final events = <QiCrossing>[];
    var i = 0;
    while (i < rawEvents.length) {
      final t = rawEvents[i].t;
      var change = 0;
      do {
        change += rawEvents[i].change;
        i++;
      } while (i < rawEvents.length && (rawEvents[i].t - t).abs() < 1e-12);
      // Preserve corner events until their two-sided visibility limits have
      // been checked; opposite contour signs can be a projected tangency.
      if (change != 0 || cornerTimes.any((v) => (v - t).abs() < 1e-12)) {
        events.add(QiCrossing(t, change));
      }
    }
    var cornerCorrections = 0;
    for (var j = 0; j < events.length; j++) {
      final event = events[j];
      if (!cornerTimes.any((t) => (t - event.t).abs() < 1e-12)) continue;
      final localFaces = <Face3>{};
      for (final hit in rawContours.where(
        (h) => (h.t - event.t).abs() < 1e-12,
      )) {
        localFaces.add(hit.contour.face);
        if (hit.u.abs() < 1e-7) {
          localFaces.addAll(_vertexFaces[_vertexKey(hit.contour.a)] ?? {});
        }
        if ((1 - hit.u).abs() < 1e-7) {
          localFaces.addAll(_vertexFaces[_vertexKey(hit.contour.b)] ?? {});
        }
      }
      final beforeT = ((j == 0 ? 0 : events[j - 1].t) + event.t) * .5;
      final afterT =
          (event.t + (j + 1 == events.length ? 1 : events[j + 1].t)) * .5;
      // Classify only the incident faces at a projected corner, on the two
      // open intervals bounded by actual contour events. This is not a
      // sampled whole-scene visibility fallback.
      final before = _localCount(a + direction * beforeT, localFaces);
      final after = _localCount(a + direction * afterT, localFaces);
      events[j] = QiCrossing(event.t, after - before);
      cornerCorrections++;
    }
    // A tangent has zero QI change but still forbids seeding exactly at its
    // singular point. Keep its geometric partition when selecting the seed.
    final firstGeometricEvent = events.isEmpty ? null : events.first.t;
    events.removeWhere((event) => event.change == 0);
    // Choose a point strictly within the first constant-QI interval. The seed
    // is measured once; regular subsequent spans are obtained by propagation.
    final seedT = firstGeometricEvent == null ? 0.5 : firstGeometricEvent * 0.5;
    final key = _vertexKey(a);
    final materialKey = _edgeKey(a, b);
    final outgoing = _adjacency.containsKey(materialKey) ? materialKey : null;
    final cached = _endpointCounts[key];
    final ownCorner = _singularVertices.contains(key);
    // This predicate depends only on the exact vertex and this engine's eye.
    // Cache it within one solve, never across camera/geometry changes.
    final onStartContour =
        reuseEndpoint &&
        _vertexContourRays.putIfAbsent(key, () => _onContourRay(a));
    final mayTransfer =
        reuseEndpoint &&
        cached != null &&
        !onStartContour &&
        (!ownCorner ||
            (cached.edge != null &&
                outgoing != null &&
                _sharesBoundary(cached.edge!, outgoing)));
    // Figure 6 is the simple internal/external-corner case of this local
    // transition. The previous global crease offset wrongly added one at
    // multi-face cliff vertices already hidden by a third incident face.
    final correction = mayTransfer
        ? _vertexLimit(a, direction) - _vertexLimit(a, cached.direction)
        : 0;
    final seed = mayTransfer
        ? cached.count + correction
        : _seedCount(a + direction * seedT);
    var count = seed;
    var at = 0.0;
    final spans = <QiSpan>[];
    for (final event in events) {
      spans.add(QiSpan(at, event.t, count));
      count += event.change;
      at = event.t;
    }
    spans.add(QiSpan(at, 1, count));
    final offset = outgoing == null ? 0 : (_cornerOffsets[outgoing] ?? 0);
    final endKey = reuseEndpoint ? _vertexKey(b) : null;
    if (reuseEndpoint &&
        !_vertexContourRays.putIfAbsent(endKey!, () => _onContourRay(b))) {
      _endpointCounts[endKey] = _EndpointState(count, offset, outgoing, a - b);
    }
    if (reuseEndpoint && !onStartContour) {
      _endpointCounts[key] = _EndpointState(seed, offset, outgoing, b - a);
    }
    return QiTrace(
      seed,
      events,
      spans,
      mayTransfer,
      cornerCorrections: cornerCorrections,
      endpointCorrection: correction,
    );
  }
}

List<QiSpan> quantitativeInvisibility(V3 a, V3 b, List<Face3> faces, V3 eye) =>
    QuantitativeVisibility(faces, eye).trace(a, b).spans;

/// Partition compound art into the material lines required by the paper,
/// then use the same contour solver on every interval. A split is an input
/// geometry event, not an occlusion answer. New contacts require a fresh seed;
/// ordinary connected material endpoints retain the Figure 6 transfer.
List<QiSpan> traceMaterialEdge(
  QuantitativeVisibility engine,
  MaterialGeometry geometry,
  V3 a,
  V3 b,
) {
  final cuts = geometry.cuts(a, b);
  if (cuts.length == 2) return engine.trace(a, b).spans;
  final spans = <QiSpan>[];
  for (var i = 0; i + 1 < cuts.length; i++) {
    final low = cuts[i], high = cuts[i + 1];
    final trace = engine.trace(
      a + (b - a) * low,
      a + (b - a) * high,
      reuseEndpoint: false,
    );
    for (final span in trace.spans) {
      // Reuse shared cut endpoints exactly. Recomputing low + (high - low)
      // can round one ulp away from high and leave a numerical gap between
      // adjoining atoms even though they share the same geometric endpoint.
      final start = span.start == 0 ? low : low + (high - low) * span.start;
      final end = span.end == 1 ? high : low + (high - low) * span.end;
      if (spans.isNotEmpty && spans.last.count == span.count) {
        final last = spans.removeLast();
        spans.add(QiSpan(last.start, end, span.count));
      } else {
        spans.add(QiSpan(start, end, span.count));
      }
    }
  }
  return spans;
}

// V3 is immutable. A weak identity cache avoids repeatedly formatting the
// same coordinates without rounding or retaining discarded animated meshes.
final _vertexKeys = Expando<String>('exact vertex coordinates');
String _vertexKey(V3 p) => _vertexKeys[p] ??=
    '${p.x == 0 ? 0 : p.x},${p.y == 0 ? 0 : p.y},${p.z == 0 ? 0 : p.z}';
String _edgeKey(V3 a, V3 b) {
  final ak = _vertexKey(a), bk = _vertexKey(b);
  return ak.compareTo(bk) <= 0 ? '$ak/$bk' : '$bk/$ak';
}

class _OrientedEdge {
  final V3 a, b;
  final Face3 face;
  final bool front;
  const _OrientedEdge(this.a, this.b, this.face, this.front);
}

class _Contour {
  final V3 a, b, plane;
  final Face3 face;
  final V3 direction, fromEye;
  late final V3 fromEyeCrossDirection = fromEye.cross(direction);
  _Contour(this.a, this.b, this.plane, this.face, V3 eye)
    : direction = b - a,
      fromEye = a - eye;
}

bool _finiteVector(V3 v) => v.x.isFinite && v.y.isFinite && v.z.isFinite;

/// A broad phase over contour-plane normals, not a visibility approximation.
/// Every normal component is enclosed by [low] and [high]. Products and sums
/// use V3.dot's operation order. IEEE rounding is monotone, so finite bounds
/// enclose the computed dots. Strictly same-side endpoints cannot produce
/// the original sweep test's interior crossing for any plane in that node.
class _ContourPlaneBounds {
  final V3 low, high;
  final List<_Contour>? leaves;
  final _ContourPlaneBounds? left, right;
  _ContourPlaneBounds(this.low, this.high, this.leaves, this.left, this.right);

  factory _ContourPlaneBounds.build(List<_Contour> contours) {
    var low = contours.first.plane, high = low;
    for (final contour in contours.skip(1)) {
      final n = contour.plane;
      low = V3(
        math.min(low.x, n.x),
        math.min(low.y, n.y),
        math.min(low.z, n.z),
      );
      high = V3(
        math.max(high.x, n.x),
        math.max(high.y, n.y),
        math.max(high.z, n.z),
      );
    }
    if (contours.length <= 8 || !_finiteVector(low) || !_finiteVector(high)) {
      return _ContourPlaneBounds(low, high, contours, null, null);
    }
    final extent = high - low;
    final axis = extent.x >= extent.y && extent.x >= extent.z
        ? 0
        : extent.y >= extent.z
        ? 1
        : 2;
    double coordinate(_Contour c) => switch (axis) {
      0 => c.plane.x,
      1 => c.plane.y,
      _ => c.plane.z,
    };
    final sorted = [...contours]
      ..sort((a, b) => coordinate(a).compareTo(coordinate(b)));
    final middle = sorted.length ~/ 2;
    return _ContourPlaneBounds(
      low,
      high,
      null,
      _ContourPlaneBounds.build(sorted.sublist(0, middle)),
      _ContourPlaneBounds.build(sorted.sublist(middle)),
    );
  }

  double lower(V3 p) =>
      (p.x >= 0 ? low.x : high.x) * p.x +
      (p.y >= 0 ? low.y : high.y) * p.y +
      (p.z >= 0 ? low.z : high.z) * p.z;
  double upper(V3 p) =>
      (p.x >= 0 ? high.x : low.x) * p.x +
      (p.y >= 0 ? high.y : low.y) * p.y +
      (p.z >= 0 ? high.z : low.z) * p.z;

  void segmentCandidates(V3 a, V3 b, List<_Contour> result) {
    final lowerA = lower(a), upperA = upper(a);
    if (lowerA.isFinite && upperA.isFinite && (lowerA > 0 || upperA < 0)) {
      final lowerB = lower(b), upperB = upper(b);
      if (lowerB.isFinite &&
          upperB.isFinite &&
          ((lowerA > 0 && lowerB > 0) || (upperA < 0 && upperB < 0))) {
        return;
      }
    }
    if (leaves != null) {
      result.addAll(leaves!);
    } else {
      left!.segmentCandidates(a, b, result);
      right!.segmentCandidates(a, b, result);
    }
  }

  void rayCandidates(V3 ray, List<_Contour> result) {
    final lo = lower(ray), hi = upper(ray);
    // Exactly the existing _onContourRay tolerance. Reject only nodes wholly
    // outside that test's accepted dot interval.
    if (lo.isFinite && hi.isFinite && (lo > 1e-7 || hi < -1e-7)) return;
    if (leaves != null) {
      result.addAll(leaves!);
    } else {
      left!.rayCandidates(ray, result);
      right!.rayCandidates(ray, result);
    }
  }
}

class _EndpointState {
  final int count, offset;
  final String? edge;
  final V3 direction;
  const _EndpointState(this.count, this.offset, this.edge, this.direction);
}

/// Immutable per-camera scalar inputs to the initial measurement.
class _SeedFace {
  final Face3 face;
  final int surface;
  final double nx, ny, nz, ox, oy, oz, numerator, roundoff;
  _SeedFace(this.face, V3 eye, this.surface)
    : nx = face.normal.x,
      ny = face.normal.y,
      nz = face.normal.z,
      ox = face.vertices.first.x,
      oy = face.vertices.first.y,
      oz = face.vertices.first.z,
      numerator = face.normal.dot(face.vertices.first - eye),
      roundoff = faceRoundoff(face);
}

class CanvasRenderer {
  static const visibleColor = Color(0xff72f4d0);
  static const onceHiddenColor = Color(0xffff997e);
  static const twiceHiddenColor = Color(0xffb29dff);

  RenderStats draw(
    Canvas canvas,
    Rect viewport,
    List<Face3> faces,
    Camera3 camera,
    RenderMode mode,
  ) {
    if (mode != RenderMode.shaded) {
      faces = faces.where((f) => f.tag != 'shadow').toList();
    }
    faces = [
      for (final f in faces)
        if (f.doubleSided &&
            f.normal.dot(camera.position - f.vertices.first) < 0)
          Face3(
            f.vertices.reversed.toList(),
            f.color,
            holes: [for (final h in f.holes) h.reversed.toList()],
            unlit: f.unlit,
            tag: f.tag,
          )
        else
          f,
    ];
    canvas.save();
    canvas.clipRect(viewport);
    final projected = <_ProjectedFace>[];
    final eye = camera.position;
    final forward = camera.forward;
    final right = camera.right;
    final up = camera.up;
    V3 view(V3 v) {
      final p = v - eye;
      return V3(p.dot(right), p.dot(up), p.dot(forward));
    }

    Offset project(V3 p) => Offset(
      viewport.center.dx + p.x * camera.focal / p.z,
      viewport.center.dy - p.y * camera.focal / p.z,
    );

    for (final face in faces) {
      if (face.vertices.length < 3) continue;
      final facing = face.normal.dot(eye - face.vertices.first) > 1e-7;
      if (!facing && !face.doubleSided) continue;
      final vertices = _clipNear(face.vertices.map(view).toList());
      if (vertices.length < 3) continue;
      final points = vertices.map(project).toList();
      final bounds = _bounds(points);
      if (!bounds.overlaps(viewport)) continue;
      final data = _ProjectedFace(
        face,
        points,
        bounds,
        vertices.fold<double>(0, (v, p) => v + p.z) / vertices.length,
      );
      projected.add(data);
    }

    if (mode == RenderMode.shaded) {
      final ordered = _painterOrder(projected, eye);
      final light = const V3(-0.45, 0.85, 0.6).normalized;
      final paint = Paint()..isAntiAlias = true;
      for (final face in ordered) {
        final path = Path()..addPolygon(face.points, true);
        var normal = face.face.normal;
        if (normal.dot(eye - face.face.center) < 0) normal = normal * -1;
        final brightness = face.face.unlit
            ? 1.0
            : 0.71 + math.max(0, normal.dot(light)) * 0.34;
        final base = face.face.color;
        paint.color = Color.from(
          alpha: base.a,
          red: (base.r * brightness).clamp(0.0, 1.0),
          green: (base.g * brightness).clamp(0.0, 1.0),
          blue: (base.b * brightness).clamp(0.0, 1.0),
        );
        paint.style = PaintingStyle.fill;
        canvas.drawPath(path, paint);
        // A matching hairline seals subpixel seams without a wireframe look.
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.45;
        canvas.drawPath(path, paint);
      }
      canvas.restore();
      return RenderStats(faces: projected.length);
    }

    final visibility = mode == RenderMode.wireframe
        ? null
        : QuantitativeVisibility(faces, eye);
    // The visibility engine already builds exact material-edge adjacency.
    // Reuse it instead of formatting/rebuilding the same topology twice more.
    final Map<String, List<_OrientedEdge>> adjacency;
    if (visibility != null) {
      adjacency = visibility._adjacency;
    } else {
      adjacency = {};
      for (final face in faces) {
        for (final loop in face.boundaries) {
          for (var i = 0; i < loop.length; i++) {
            final a = loop[i], b = loop[(i + 1) % loop.length];
            adjacency.putIfAbsent(
              _edgeKey(a, b),
              () => [_OrientedEdge(a, b, face, false)],
            );
          }
        }
      }
    }
    final edges = <_Edge>[];
    for (final adjacent in adjacency.values) {
      final originalA = adjacent.first.a;
      var a = originalA, b = adjacent.first.b;
      if (mode != RenderMode.wireframe) {
        if (adjacent.every(
          (e) => e.face.normal.dot(eye - e.face.vertices.first) <= 1e-7,
        )) {
          continue;
        }
        // Coplanar triangulation diagonals are not material edges.
        if (adjacent.length == 2 &&
            (adjacent[0].face.normal - adjacent[1].face.normal).length < 1e-7) {
          continue;
        }
      }
      final av = view(a), bv = view(b);
      if (av.z < 0.2 && bv.z < 0.2) continue;
      if (av.z < 0.2) a = a + (b - a) * ((0.2 - av.z) / (bv.z - av.z));
      if (bv.z < 0.2) {
        b = b + (originalA - b) * ((0.2 - bv.z) / (av.z - bv.z));
      }
      final start = project(view(a)), end = project(view(b));
      final bounds = Rect.fromPoints(start, end).inflate(0.5);
      if (!bounds.overlaps(viewport)) continue;
      edges.add(_Edge(a, b, start, end, bounds));
    }
    final material = mode == RenderMode.wireframe
        ? null
        : MaterialGeometry(faces);
    var visible = 0;
    var hidden = 0;
    final paint = Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.3;
    for (final edge in edges) {
      if (mode == RenderMode.wireframe) {
        paint.color = const Color(0xff83c5ca);
        canvas.drawLine(edge.start, edge.end, paint);
        continue;
      }
      final spans = traceMaterialEdge(visibility!, material!, edge.a, edge.b);
      for (final span in spans) {
        final a = project(view(edge.a + (edge.b - edge.a) * span.start));
        final b = project(view(edge.a + (edge.b - edge.a) * span.end));
        if (span.count == 0) {
          visible++;
          paint
            ..color = visibleColor
            ..strokeWidth = 1.5;
          canvas.drawLine(a, b, paint);
        } else {
          hidden++;
          if (mode == RenderMode.qi) {
            paint
              ..color = (span.count == 1 ? onceHiddenColor : twiceHiddenColor)
                  .withValues(alpha: 0.72)
              ..strokeWidth = 1.2;
            _dashedLine(canvas, a, b, paint);
          }
        }
      }
    }
    canvas.restore();
    return RenderStats(
      faces: projected.length,
      edges: edges.length,
      visible: visible,
      hidden: hidden,
    );
  }

  /// Keep the far-to-near preference, but enforce geometric ordering whenever
  /// a separating face plane proves one overlapping polygon is behind another.
  /// This fixes wall decals without an arbitrary "draw decorations last" rule.
  /// Cyclic/interpenetrating polygons still require polygon splitting for a
  /// general solution; ambiguous pairs retain their mean-depth preference.
  static List<_ProjectedFace> _painterOrder(
    List<_ProjectedFace> faces,
    V3 eye,
  ) {
    faces.sort((a, b) => b.depth.compareTo(a.depth));
    final count = faces.length;
    if (count < 2) return faces;
    final normals = <V3>[];
    final distances = <double>[];
    for (final face in faces) {
      var normal = face.face.normal;
      if (normal.dot(eye - face.face.vertices.first) < 0) normal = normal * -1;
      normals.add(normal);
      distances.add(normal.dot(face.face.vertices.first));
    }
    final next = List.generate(count, (_) => <int>[]);
    final incoming = List.filled(count, 0);
    bool behind(List<V3> vertices, V3 normal, double distance) {
      var strictly = false;
      for (final p in vertices) {
        final side = normal.dot(p) - distance;
        if (side > 1e-6) return false;
        if (side < -1e-6) strictly = true;
      }
      return strictly;
    }

    for (var i = 0; i < count; i++) {
      final a = faces[i];
      for (var j = i + 1; j < count; j++) {
        final b = faces[j];
        if (!a.bounds.overlaps(b.bounds)) continue;
        if (normals[i].dot(normals[j]) > 1 - 1e-8 &&
            (distances[i] - distances[j]).abs() < 1e-6) {
          continue;
        }
        final aBehind = behind(a.face.vertices, normals[j], distances[j]);
        final bBehind = behind(b.face.vertices, normals[i], distances[i]);
        if (aBehind == bBehind || !_polygonsOverlap(a.points, b.points)) {
          continue;
        }
        final first = aBehind ? i : j, second = aBehind ? j : i;
        next[first].add(second);
        incoming[second]++;
      }
    }
    final ready = <int>[
      for (var i = 0; i < count; i++)
        if (incoming[i] == 0) i,
    ];
    final emitted = List.filled(count, false);
    final output = <_ProjectedFace>[];
    void enqueue(int value) {
      var low = 0, high = ready.length;
      while (low < high) {
        final middle = (low + high) ~/ 2;
        if (ready[middle] < value) {
          low = middle + 1;
        } else {
          high = middle;
        }
      }
      ready.insert(low, value);
    }

    while (output.length < count) {
      // A genuine cycle needs split polygons; preserve the original painter
      // preference for that component instead of blocking or looping.
      final current = ready.isEmpty
          ? emitted.indexOf(false)
          : ready.removeAt(0);
      if (emitted[current]) continue;
      emitted[current] = true;
      output.add(faces[current]);
      for (final child in next[current]) {
        incoming[child]--;
        if (incoming[child] == 0 && !emitted[child]) enqueue(child);
      }
    }
    return output;
  }

  static bool _polygonsOverlap(List<Offset> a, List<Offset> b) {
    for (final polygon in [a, b]) {
      for (var i = 0; i < polygon.length; i++) {
        final edge = polygon[(i + 1) % polygon.length] - polygon[i];
        final nx = -edge.dy, ny = edge.dx;
        if (nx * nx + ny * ny < 1e-10) continue;
        var amin = double.infinity, amax = double.negativeInfinity;
        var bmin = double.infinity, bmax = double.negativeInfinity;
        for (final p in a) {
          final d = p.dx * nx + p.dy * ny;
          amin = math.min(amin, d);
          amax = math.max(amax, d);
        }
        for (final p in b) {
          final d = p.dx * nx + p.dy * ny;
          bmin = math.min(bmin, d);
          bmax = math.max(bmax, d);
        }
        if (amax <= bmin + 1e-7 || bmax <= amin + 1e-7) return false;
      }
    }
    return true;
  }

  static List<V3> _clipNear(List<V3> vertices) {
    const near = 0.2;
    final output = <V3>[];
    var previous = vertices.last;
    for (final current in vertices) {
      if ((previous.z >= near) != (current.z >= near)) {
        final t = (near - previous.z) / (current.z - previous.z);
        output.add(previous + (current - previous) * t);
      }
      if (current.z >= near) output.add(current);
      previous = current;
    }
    return output;
  }

  static Rect _bounds(List<Offset> points) {
    var left = points.first.dx;
    var right = left;
    var top = points.first.dy;
    var bottom = top;
    for (final p in points.skip(1)) {
      left = math.min(left, p.dx);
      right = math.max(right, p.dx);
      top = math.min(top, p.dy);
      bottom = math.max(bottom, p.dy);
    }
    return Rect.fromLTRB(left, top, right, bottom);
  }

  static void _dashedLine(Canvas canvas, Offset a, Offset b, Paint paint) {
    final d = b - a;
    final length = d.distance;
    if (length < 0.01) return;
    for (var s = 0.0; s < length; s += 9) {
      canvas.drawLine(
        a + d * (s / length),
        a + d * (math.min(s + 5, length) / length),
        paint,
      );
    }
  }
}

class _ProjectedFace {
  final Face3 face;
  final List<Offset> points;
  final Rect bounds;
  final double depth;
  const _ProjectedFace(this.face, this.points, this.bounds, this.depth);
}

class _Edge {
  final V3 a, b;
  final Offset start, end;
  final Rect bounds;
  const _Edge(this.a, this.b, this.start, this.end, this.bounds);
}
