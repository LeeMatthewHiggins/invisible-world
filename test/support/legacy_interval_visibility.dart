// Archived baseline implementation, retained ONLY for regression comparison.
// The production app no longer imports or calls this face-interval solver.
import 'dart:math' as math;
import 'dart:ui';
import 'package:invisible_world/geometry.dart';
import 'package:invisible_world/renderer.dart' show QiSpan, QiCrossing;

String _planeKey(Face3 f) {
  final n = f.normal;
  final d = n.dot(f.vertices.first);
  return '${(n.x * 1e6).round()},${(n.y * 1e6).round()},'
      '${(n.z * 1e6).round()},${(d * 1e6).round()}';
}

/// Modern extension used only for the compound game world. Unlike the 1967
/// contour-only algorithm, this also introduces events when a target edge
/// pierces a face. Convex face-shadow intervals are clipped analytically, then
/// swept. It is intentionally a separate engine from QuantitativeVisibility.
class FaceIntervalVisibility {
  final List<_FaceShadow> _shadows;
  FaceIntervalVisibility(
    List<Face3> faces,
    V3 eye, {
    Camera3? camera,
    Rect? viewport,
  }) : _shadows = [
         for (final face in faces)
           if (face.normal.dot(eye - face.vertices.first) > 1e-7)
             _FaceShadow(face, eye, camera, viewport),
       ];

  List<QiSpan> trace(V3 a, V3 b, {Rect? bounds}) {
    final sheets = <String, List<({double start, double end})>>{};
    for (final shadow in _shadows) {
      if (bounds != null &&
          shadow.bounds != null &&
          !shadow.bounds!.inflate(0.5).overlaps(bounds)) {
        continue;
      }
      final interval = shadow.interval(a, b);
      if (interval != null) {
        sheets.putIfAbsent(shadow.key, () => []).add(interval);
      }
    }
    final events = <QiCrossing>[];
    for (final intervals in sheets.values) {
      intervals.sort((a, b) => a.start.compareTo(b.start));
      var start = intervals.first.start, end = intervals.first.end;
      for (final interval in intervals.skip(1)) {
        if (interval.start <= end + 1e-8) {
          end = math.max(end, interval.end);
        } else {
          events.add(QiCrossing(start, 1));
          events.add(QiCrossing(end, -1));
          start = interval.start;
          end = interval.end;
        }
      }
      events.add(QiCrossing(start, 1));
      events.add(QiCrossing(end, -1));
    }
    events.sort((a, b) => a.t.compareTo(b.t));
    final spans = <QiSpan>[];
    var count = 0, index = 0;
    var at = 0.0;
    while (index < events.length) {
      final t = events[index].t.clamp(0.0, 1.0);
      if (t - at > 1e-8) spans.add(QiSpan(at, t, count));
      var change = 0;
      do {
        change += events[index++].change;
      } while (index < events.length && (events[index].t - t).abs() < 1e-8);
      count += change;
      at = t;
    }
    if (1 - at > 1e-8) spans.add(QiSpan(at, 1, count));
    return spans;
  }
}

class _FaceShadow {
  final Face3 face;
  final V3 eye;
  final V3 normal;
  final String key;
  final List<V3> planes = [];
  Rect? bounds;
  _FaceShadow(this.face, this.eye, Camera3? camera, Rect? viewport)
    : normal = face.normal,
      key = _planeKey(face) {
    final center = face.center - eye;
    for (var i = 0; i < face.vertices.length; i++) {
      var plane = (face.vertices[i] - eye)
          .cross(face.vertices[(i + 1) % face.vertices.length] - eye)
          .normalized;
      if (plane.dot(center) < 0) plane = plane * -1;
      planes.add(plane);
    }
    if (camera != null && viewport != null) {
      final projected = [
        for (final vertex in face.vertices) camera.project(vertex, viewport),
      ];
      // A face crossing the near plane keeps a conservative unbounded box.
      if (projected.every((p) => p != null)) {
        final points = projected.cast<Offset>();
        var rect = Rect.fromPoints(points.first, points.first);
        for (final point in points.skip(1)) {
          rect = rect.expandToInclude(Rect.fromPoints(point, point));
        }
        bounds = rect;
      }
    }
  }

  ({double start, double end})? interval(V3 a, V3 b) {
    var low = 0.0, high = 1.0;
    bool clip(double da, double db) {
      if (da < 0 && db < 0) return false;
      if (da >= 0 && db >= 0) return true;
      final t = da / (da - db);
      if (da < 0) {
        low = math.max(low, t);
      } else {
        high = math.min(high, t);
      }
      return high - low > 1e-8;
    }

    if (!clip(
      -normal.dot(a - face.vertices.first) - 1e-6,
      -normal.dot(b - face.vertices.first) - 1e-6,
    )) {
      return null;
    }
    for (final plane in planes) {
      if (!clip(plane.dot(a - eye), plane.dot(b - eye))) return null;
    }
    return (start: low, end: high);
  }
}
