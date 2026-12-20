import 'dart:math' as math;
import '../geometry.dart';
import '../material_geometry.dart';
import '../paper_membership.dart';
import 'topology.dart';
import 'tolerances.dart';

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
/// Geometry preparation and vertex handling extend the original method.
/// Intersection arithmetic uses doubles; membership signs have exact fallback.
class QuantitativeVisibility {
  final List<Face3> faces;
  final V3 eye;
  final List<_Contour> _contours = [];
  final List<Face3> _front = [];
  final Map<String, _EndpointState> _endpointCounts = {};
  final Map<String, List<OrientedEdge>> _adjacency = {};
  final Map<String, Set<Face3>> _vertexFaces = {};
  final Map<String, int> _cornerOffsets = {};
  final Map<Face3, int> _surfaceIds = {};
  final Map<String, List<Face3>> _contacts = {};
  final Set<String> _singularVertices = {};
  final Map<String, bool> _vertexContourRays = {};
  // These private synchronous searches do not nest or expose their results.
  // Reuse storage within this camera solve; every query still visits its full
  // conservative candidate set and performs the original contour tests.
  final List<_Contour> _eventCandidateScratch = [];
  final List<_Contour> _rayCandidateScratch = [];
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
    _buildAdjacency();
    _mergeCoplanarSurfaces();
    _buildContours();
    _adjacency.updateAll((key, edges) => List.unmodifiable(edges));
  }

  void _buildAdjacency() {
    for (final face in faces) {
      validatePlanarFace(face);
      _surfaceIds[face] = _surfaceIds.length;
      final front = face.normal.dot(eye - face.vertices.first) > 0;
      if (front) _front.add(face);
      for (final loop in face.boundaries) {
        for (var i = 0; i < loop.length; i++) {
          final a = loop[i];
          final b = loop[(i + 1) % loop.length];
          _vertexFaces.putIfAbsent(vertexKey(a), () => {}).add(face);
          _adjacency
              .putIfAbsent(edgeKey(a, b), () => [])
              .add(OrientedEdge(a, b, face, front));
        }
      }
    }
  }

  void _mergeCoplanarSurfaces() {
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

    for (final edges in _adjacency.values) {
      if (edges.length != 2) continue;
      final a = edges[0].face, b = edges[1].face;
      if ((a.normal - b.normal).length > VisibilityTolerance.coplanarNormal) {
        continue;
      }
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
  }

  void _buildContours() {
    for (final edges in _adjacency.values) {
      final front = edges.where((e) => e.front).toList();
      final contour = front.length == 1;
      if (edges.length == 2 && contour) {
        final side = edges[0].face.normal.dot(
          edges[1].face.normal.cross(edges[1].b - edges[1].a),
        );
        if (side > VisibilityTolerance.cornerSense) {
          _cornerOffsets[edgeKey(edges[0].a, edges[0].b)] = 1;
        }
      }
      // Two visible adjacent faces meet at a material edge, not a contour.
      if (!contour) continue;
      final e = front.first;
      final normal = (e.a - eye).cross(e.b - eye);
      if (normal.length < VisibilityTolerance.contourArea) continue;
      _contours.add(_Contour(e.a, e.b, normal.normalized, e.face, eye));
      _singularVertices.add(vertexKey(e.a));
      _singularVertices.add(vertexKey(e.b));
    }
  }

  /// Material-edge adjacency is fixed after construction.
  Iterable<List<OrientedEdge>> get materialEdges => _adjacency.values;

  int get contourCount => _contours.length;

  Iterable<_Contour> _eventCandidates(V3 a, V3 b) {
    final bounds = _contourBounds;
    if (bounds == null || !_finiteVector(a) || !_finiteVector(b)) {
      return _contours;
    }
    final result = _eventCandidateScratch..clear();
    bounds.segmentCandidates(a, b, result);
    // Each event is evaluated independently; the existing crossing-time sort
    // defines propagation order. Sorting candidates adds no information.
    return result;
  }

  Iterable<_Contour> _rayCandidates(V3 ray) {
    final bounds = _contourBounds;
    if (bounds == null || !_finiteVector(ray)) return _contours;
    final result = _rayCandidateScratch..clear();
    bounds.rayCandidates(ray, result);
    // This is an existence query, independent of candidate traversal order.
    return result;
  }

  /// Figure 6's local QI contribution: an internal corner that is a contour.
  int cornerOffset(V3 a, V3 b) => _cornerOffsets[edgeKey(a, b)] ?? 0;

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
    final step = math.min(
      t * .5,
      VisibilityTolerance.precedingPointDistance / directionLength,
    );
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
      vertexKey(vertex),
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
      final where = _seedFaceLocation(point, ray, data);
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

  BoundaryLocation _seedFaceLocation(V3 point, V3 ray, _SeedFace data) {
    // Same operation order as n.dot(point-o), without allocating a temporary
    // vector for every candidate face.
    final side =
        data.nx * (point.x - data.ox) +
        data.ny * (point.y - data.oy) +
        data.nz * (point.z - data.oz);
    if (side >= -data.roundoff) return BoundaryLocation.outside;
    final denominator = data.nx * ray.x + data.ny * ray.y + data.nz * ray.z;
    if (denominator == 0) return BoundaryLocation.outside;
    final depth = data.numerator / denominator;
    if (depth <= 0 || depth >= 1) return BoundaryLocation.outside;
    return locateInFace(eye + ray * depth, data.face);
  }

  bool _onContourRay(V3 point) {
    final ray = point - eye;
    for (final edge in _rayCandidates(ray)) {
      if (edge.plane.dot(ray).abs() >
          VisibilityTolerance.contourPlaneDistance) {
        continue;
      }
      final d = edge.direction;
      // Preserve V3.cross/dot operation order while avoiding temporary
      // vectors in this per-contour hot loop.
      final cx = ray.y * d.z - ray.z * d.y;
      final cy = ray.z * d.x - ray.x * d.z;
      final cz = ray.x * d.y - ray.y * d.x;
      final den = cx * cx + cy * cy + cz * cz;
      if (den < VisibilityTolerance.parallelCrossSquared) continue;
      final c = edge.fromEye;
      final u =
          ((c.y * ray.z - c.z * ray.y) * cx +
              (c.z * ray.x - c.x * ray.z) * cy +
              (c.x * ray.y - c.y * ray.x) * cz) /
          den;
      final cd = edge.fromEyeCrossDirection;
      final depth = (cd.x * cx + cd.y * cy + cd.z * cz) / den;
      if (u >= -VisibilityTolerance.endpointParameter &&
          u <= 1 + VisibilityTolerance.endpointParameter &&
          depth > 0 &&
          depth < 1 - VisibilityTolerance.endpointParameter) {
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

  _RawCrossings _detectCrossings(V3 a, V3 b) {
    final direction = b - a;
    final directionLength = direction.length;
    final aFromEye = a - eye, bFromEye = b - eye;
    final rawEvents = <QiCrossing>[];
    final cornerTimes = <double>[];
    final rawContours = <({double t, _Contour contour, double u})>[];
    for (final contour in _eventCandidates(aFromEye, bFromEye)) {
      final t = _crossingParameter(contour, aFromEye, bFromEye);
      if (t == null) continue;
      final u = _nearerContourParameter(a, direction, t, contour);
      if (u == null) continue;
      if (u.abs() < VisibilityTolerance.endpointParameter ||
          (1 - u).abs() < VisibilityTolerance.endpointParameter) {
        cornerTimes.add(t);
      }
      rawEvents.add(
        QiCrossing(
          t,
          _crossingChange(a, direction, directionLength, t, contour),
        ),
      );
      rawContours.add((t: t, contour: contour, u: u));
    }
    return _RawCrossings(rawEvents, cornerTimes, rawContours);
  }

  static double? _crossingParameter(
    _Contour contour,
    V3 aFromEye,
    V3 bFromEye,
  ) {
    final da = contour.plane.dot(aFromEye);
    final db = contour.plane.dot(bFromEye);
    // Same-side finite endpoints cannot yield 0 < da/(da-db) < 1.
    // Avoid that division for broad-phase false positives; retain the
    // original path for nonfinite/indeterminate dot products.
    if (((da >= 0 && db >= 0) || (da <= 0 && db <= 0)) &&
        da.isFinite &&
        db.isFinite) {
      return null;
    }
    final denominator = da - db;
    if (denominator == 0) return null;
    final t = da / denominator;
    if (t <= 0 || t >= 1) return null;
    return t;
  }

  double? _nearerContourParameter(
    V3 a,
    V3 direction,
    double t,
    _Contour contour,
  ) {
    // Same arithmetic as point = a + direction*t, ray = point-eye,
    // followed by ray.cross(edge).dot(...), without allocating vectors.
    final rx = (a.x + direction.x * t) - eye.x;
    final ry = (a.y + direction.y * t) - eye.y;
    final rz = (a.z + direction.z * t) - eye.z;
    final edge = contour.direction;
    final cx = ry * edge.z - rz * edge.y;
    final cy = rz * edge.x - rx * edge.z;
    final cz = rx * edge.y - ry * edge.x;
    final den = cx * cx + cy * cy + cz * cz;
    if (den < VisibilityTolerance.parallelCrossSquared) return null;
    final c = contour.fromEye;
    final u =
        ((c.y * rz - c.z * ry) * cx +
            (c.z * rx - c.x * rz) * cy +
            (c.x * ry - c.y * rx) * cz) /
        den;
    final cd = contour.fromEyeCrossDirection;
    final depth = (cd.x * cx + cd.y * cy + cd.z * cz) / den;
    if (u < -VisibilityTolerance.segmentParameterPadding ||
        u > 1 + VisibilityTolerance.segmentParameterPadding) {
      return null;
    }
    if (depth <= VisibilityTolerance.endpointParameter ||
        depth >= 1 - VisibilityTolerance.endpointParameter) {
      return null;
    }
    return u;
  }

  List<QiCrossing> _groupCrossings(_RawCrossings raw) {
    final rawEvents = raw.events, cornerTimes = raw.cornerTimes;
    rawEvents.sort((a, b) => a.t.compareTo(b.t));
    final events = <QiCrossing>[];
    var i = 0;
    while (i < rawEvents.length) {
      final t = rawEvents[i].t;
      var change = 0;
      do {
        change += rawEvents[i].change;
        i++;
      } while (i < rawEvents.length &&
          (rawEvents[i].t - t).abs() < VisibilityTolerance.eventParameterMerge);
      // Preserve corner events until their two-sided visibility limits have
      // been checked; opposite contour signs can be a projected tangency.
      if (change != 0 ||
          cornerTimes.any(
            (v) => (v - t).abs() < VisibilityTolerance.eventParameterMerge,
          )) {
        events.add(QiCrossing(t, change));
      }
    }
    return events;
  }

  int _correctCorners(V3 a, V3 b, _RawCrossings raw, List<QiCrossing> events) {
    final direction = b - a,
        cornerTimes = raw.cornerTimes,
        rawContours = raw.contours;
    var cornerCorrections = 0;
    for (var j = 0; j < events.length; j++) {
      final event = events[j];
      if (!cornerTimes.any(
        (t) => (t - event.t).abs() < VisibilityTolerance.eventParameterMerge,
      )) {
        continue;
      }
      final localFaces = <Face3>{};
      for (final hit in rawContours.where(
        (h) => (h.t - event.t).abs() < VisibilityTolerance.eventParameterMerge,
      )) {
        localFaces.add(hit.contour.face);
        if (hit.u.abs() < VisibilityTolerance.endpointParameter) {
          localFaces.addAll(_vertexFaces[vertexKey(hit.contour.a)] ?? {});
        }
        if ((1 - hit.u).abs() < VisibilityTolerance.endpointParameter) {
          localFaces.addAll(_vertexFaces[vertexKey(hit.contour.b)] ?? {});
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
    return cornerCorrections;
  }

  _CrossingEvents _crossingEvents(V3 a, V3 b) {
    final raw = _detectCrossings(a, b);
    final events = _groupCrossings(raw);
    final cornerCorrections = _correctCorners(a, b, raw, events);
    // A tangent has zero QI change but still forbids seeding exactly at its
    // singular point. Keep its geometric partition when selecting the seed.
    final firstGeometricEvent = events.isEmpty ? null : events.first.t;
    events.removeWhere((event) => event.change == 0);
    return _CrossingEvents(events, cornerCorrections, firstGeometricEvent);
  }

  QiTrace trace(V3 a, V3 b, {bool reuseEndpoint = true}) {
    final direction = b - a;
    final crossings = _crossingEvents(a, b);
    final events = crossings.events;
    final firstGeometricEvent = crossings.firstGeometricEvent;
    // Choose a point strictly within the first constant-QI interval. The seed
    // is measured once; regular subsequent spans are obtained by propagation.
    final seedT = firstGeometricEvent == null ? 0.5 : firstGeometricEvent * 0.5;
    final key = vertexKey(a);
    final materialKey = edgeKey(a, b);
    final outgoing = _adjacency.containsKey(materialKey) ? materialKey : null;
    final cached = _endpointCounts[key];
    final ownCorner = _singularVertices.contains(key);
    // This predicate depends only on the exact vertex and this engine's eye.
    // Cache it within one solve, never across camera/geometry changes.
    final onStartContour =
        reuseEndpoint &&
        _vertexContourRays.putIfAbsent(key, () => _onContourRay(a));
    final mayTransfer = _mayTransferEndpoint(
      reuseEndpoint,
      cached,
      onStartContour,
      ownCorner,
      outgoing,
    );
    // Figure 6 is the simple internal/external-corner case of this local
    // transition. The previous global crease offset wrongly added one at
    // multi-face cliff vertices already hidden by a third incident face.
    final correction = mayTransfer
        ? _vertexLimit(a, direction) - _vertexLimit(a, cached!.direction)
        : 0;
    final seed = mayTransfer
        ? cached!.count + correction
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
    _cacheEndpoints(
      a,
      b,
      key,
      outgoing,
      seed,
      count,
      reuseEndpoint: reuseEndpoint,
      onStartContour: onStartContour,
    );
    return QiTrace(
      seed,
      events,
      spans,
      mayTransfer,
      cornerCorrections: crossings.cornerCorrections,
      endpointCorrection: correction,
    );
  }

  bool _mayTransferEndpoint(
    bool reuseEndpoint,
    _EndpointState? cached,
    bool onStartContour,
    bool ownCorner,
    String? outgoing,
  ) =>
      reuseEndpoint &&
      cached != null &&
      !onStartContour &&
      (!ownCorner ||
          (cached.edge != null &&
              outgoing != null &&
              _sharesBoundary(cached.edge!, outgoing)));

  void _cacheEndpoints(
    V3 a,
    V3 b,
    String key,
    String? outgoing,
    int seed,
    int count, {
    required bool reuseEndpoint,
    required bool onStartContour,
  }) {
    final endKey = reuseEndpoint ? vertexKey(b) : null;
    if (reuseEndpoint &&
        !_vertexContourRays.putIfAbsent(endKey!, () => _onContourRay(b))) {
      _endpointCounts[endKey] = _EndpointState(count, outgoing, a - b);
    }
    if (reuseEndpoint && !onStartContour) {
      _endpointCounts[key] = _EndpointState(seed, outgoing, b - a);
    }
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

class _Contour {
  final V3 a, b, plane;
  final Face3 face;
  final V3 direction, fromEye;
  // The BVH groups unoriented planes. Exact crossing tests retain [plane].
  late final V3 boundsPlane = _canonicalPlane(plane);
  late final V3 fromEyeCrossDirection = fromEye.cross(direction);
  _Contour(this.a, this.b, this.plane, this.face, V3 eye)
    : direction = b - a,
      fromEye = a - eye;
}

bool _finiteVector(V3 v) => v.x.isFinite && v.y.isFinite && v.z.isFinite;

V3 _canonicalPlane(V3 plane) {
  if (!_finiteVector(plane)) return plane;
  // One common hemisphere gives tighter boxes than separate sign choices
  // for the dominant axes. Both signed zeros compare equal to zero here.
  final leading = plane.x != 0
      ? plane.x
      : plane.y != 0
      ? plane.y
      : plane.z;
  return leading < 0 ? V3(-plane.x, -plane.y, -plane.z) : plane;
}

/// A broad phase over contour-plane normals, not a visibility approximation.
/// Every normal component is enclosed by [low] and [high]. Products and sums
/// use V3.dot's operation order. IEEE rounding is monotone, so finite bounds
/// enclose the computed dots. Strictly same-side endpoints cannot produce
/// the original sweep test's interior crossing for any plane in that node.
/// Normals are sign-canonicalized only for this index: n and -n define the
/// same plane. Under finite IEEE round-to-nearest arithmetic, negating all
/// terms negates their sum (apart from zero's sign). Strict same-side rejection
/// and the symmetric contour-ray tolerance are invariant to that sign, and
/// both signed zeros remain non-rejecting. Nonfinite bounds keep the fallback.
class _ContourPlaneBounds {
  final V3 low, high;
  final List<_Contour>? leaves;
  final _ContourPlaneBounds? left, right;
  _ContourPlaneBounds(this.low, this.high, this.leaves, this.left, this.right);

  factory _ContourPlaneBounds.build(List<_Contour> contours) {
    var low = contours.first.boundsPlane, high = low;
    for (final contour in contours.skip(1)) {
      final n = contour.boundsPlane;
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
      0 => c.boundsPlane.x,
      1 => c.boundsPlane.y,
      _ => c.boundsPlane.z,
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

  double lower(V3 p) => _dotBound(p, low, high);
  double upper(V3 p) => _dotBound(p, high, low);

  static double _dotBound(V3 p, V3 positive, V3 negative) =>
      (p.x >= 0 ? positive.x : negative.x) * p.x +
      (p.y >= 0 ? positive.y : negative.y) * p.y +
      (p.z >= 0 ? positive.z : negative.z) * p.z;

  void segmentCandidates(V3 a, V3 b, List<_Contour> result) {
    final lowerA = lower(a), upperA = upper(a);
    if (lowerA.isFinite && upperA.isFinite && (lowerA > 0 || upperA < 0)) {
      if (_sameSideAt(b, lowerA, upperA)) return;
    }
    if (leaves != null) {
      result.addAll(leaves!);
    } else {
      left!.segmentCandidates(a, b, result);
      right!.segmentCandidates(a, b, result);
    }
  }

  bool _sameSideAt(V3 b, double lowerA, double upperA) {
    final lowerB = lower(b), upperB = upper(b);
    return lowerB.isFinite &&
        upperB.isFinite &&
        ((lowerA > 0 && lowerB > 0) || (upperA < 0 && upperB < 0));
  }

  void rayCandidates(V3 ray, List<_Contour> result) {
    final lo = lower(ray), hi = upper(ray);
    // Exactly the existing _onContourRay tolerance. Reject only nodes wholly
    // outside that test's accepted dot interval.
    if (lo.isFinite &&
        hi.isFinite &&
        (lo > VisibilityTolerance.contourPlaneDistance ||
            hi < -VisibilityTolerance.contourPlaneDistance)) {
      return;
    }
    if (leaves != null) {
      result.addAll(leaves!);
    } else {
      left!.rayCandidates(ray, result);
      right!.rayCandidates(ray, result);
    }
  }
}

class _EndpointState {
  final int count;
  final String? edge;
  final V3 direction;
  const _EndpointState(this.count, this.edge, this.direction);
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

class _CrossingEvents {
  final List<QiCrossing> events;
  final int cornerCorrections;
  final double? firstGeometricEvent;
  const _CrossingEvents(
    this.events,
    this.cornerCorrections,
    this.firstGeometricEvent,
  );
}

class _RawCrossings {
  final List<QiCrossing> events;
  final List<double> cornerTimes;
  final List<({double t, _Contour contour, double u})> contours;
  const _RawCrossings(this.events, this.cornerTimes, this.contours);
}
