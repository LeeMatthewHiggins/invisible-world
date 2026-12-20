import 'dart:math' as math;
import 'dart:ui';
import 'geometry.dart';
import 'material_geometry.dart';
import 'visibility/quantitative_visibility.dart';
import 'visibility/topology.dart';

export 'visibility/quantitative_visibility.dart';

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
    faces = _orientFaces(faces, camera.position);
    canvas.save();
    canvas.clipRect(viewport);
    final projection = _Projection(camera, viewport);
    final projectedFaces = _countProjectedFaces(faces, projection);
    final visibility = mode == RenderMode.wireframe
        ? null
        : QuantitativeVisibility(faces, projection.eye);
    // The visibility engine already builds exact material-edge adjacency.
    // Reuse it instead of formatting/rebuilding the same topology twice more.
    final adjacency = visibility?.materialEdges ?? _wireframeEdges(faces);
    final edges = _projectEdges(adjacency, projection, mode);
    final material = mode == RenderMode.wireframe
        ? null
        : MaterialGeometry(faces);
    final counts = _drawEdges(
      canvas,
      projection,
      edges,
      mode,
      visibility,
      material,
    );
    canvas.restore();
    return RenderStats(
      faces: projectedFaces,
      edges: edges.length,
      visible: counts.visible,
      hidden: counts.hidden,
    );
  }

  static List<Face3> _orientFaces(List<Face3> faces, V3 eye) => [
    for (final face in faces)
      if (face.doubleSided && face.normal.dot(eye - face.vertices.first) < 0)
        Face3(
          face.vertices.reversed.toList(),
          holes: [for (final hole in face.holes) hole.reversed.toList()],
          tag: face.tag,
        )
      else
        face,
  ];

  static int _countProjectedFaces(List<Face3> faces, _Projection projection) {
    var count = 0;
    final view = projection.view, project = projection.project;
    for (final face in faces) {
      if (face.vertices.length < 3) continue;
      final facing =
          face.normal.dot(projection.eye - face.vertices.first) > 1e-7;
      if (!facing && !face.doubleSided) continue;
      final vertices = _clipNear(face.vertices.map(view).toList());
      if (vertices.length < 3) continue;
      final points = vertices.map(project).toList();
      final bounds = _bounds(points);
      if (!bounds.overlaps(projection.viewport)) continue;
      count++;
    }
    return count;
  }

  static Iterable<List<OrientedEdge>> _wireframeEdges(List<Face3> faces) {
    final edges = <String, List<OrientedEdge>>{};
    for (final face in faces) {
      for (final loop in face.boundaries) {
        for (var i = 0; i < loop.length; i++) {
          final a = loop[i], b = loop[(i + 1) % loop.length];
          edges.putIfAbsent(
            edgeKey(a, b),
            () => [OrientedEdge(a, b, face, false)],
          );
        }
      }
    }
    return edges.values;
  }

  static List<_Edge> _projectEdges(
    Iterable<List<OrientedEdge>> adjacency,
    _Projection projection,
    RenderMode mode,
  ) {
    final edges = <_Edge>[];
    for (final adjacent in adjacency) {
      final edge = _projectEdge(adjacent, projection, mode);
      if (edge != null) edges.add(edge);
    }
    return edges;
  }

  static bool _suppressMaterialEdge(List<OrientedEdge> adjacent, V3 eye) {
    if (adjacent.every(
      (e) => e.face.normal.dot(eye - e.face.vertices.first) <= 1e-7,
    )) {
      return true;
    }
    // Coplanar triangulation diagonals are not material edges.
    return adjacent.length == 2 &&
        (adjacent[0].face.normal - adjacent[1].face.normal).length < 1e-7;
  }

  static _Edge? _projectEdge(
    List<OrientedEdge> adjacent,
    _Projection projection,
    RenderMode mode,
  ) {
    final originalA = adjacent.first.a;
    var a = originalA, b = adjacent.first.b;
    if (mode != RenderMode.wireframe &&
        _suppressMaterialEdge(adjacent, projection.eye)) {
      return null;
    }
    final av = projection.view(a), bv = projection.view(b);
    if (av.z < 0.2 && bv.z < 0.2) return null;
    if (av.z < 0.2) a = a + (b - a) * ((0.2 - av.z) / (bv.z - av.z));
    if (bv.z < 0.2) {
      b = b + (originalA - b) * ((0.2 - bv.z) / (av.z - bv.z));
    }
    final start = projection.project(projection.view(a));
    final end = projection.project(projection.view(b));
    final bounds = Rect.fromPoints(start, end).inflate(0.5);
    if (!bounds.overlaps(projection.viewport)) return null;
    return _Edge(a, b, start, end);
  }

  static ({int visible, int hidden}) _drawEdges(
    Canvas canvas,
    _Projection projection,
    List<_Edge> edges,
    RenderMode mode,
    QuantitativeVisibility? visibility,
    MaterialGeometry? material,
  ) {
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
        final a = projection.project(
          projection.view(edge.a + (edge.b - edge.a) * span.start),
        );
        final b = projection.project(
          projection.view(edge.a + (edge.b - edge.a) * span.end),
        );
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
    return (visible: visible, hidden: hidden);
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

class _Edge {
  final V3 a, b;
  final Offset start, end;
  const _Edge(this.a, this.b, this.start, this.end);
}

/// Camera basis shared by every projection in a single draw call.
class _Projection {
  final Camera3 camera;
  final Rect viewport;
  final V3 eye, forward, right, up;
  _Projection(this.camera, this.viewport)
    : eye = camera.position,
      forward = camera.forward,
      right = camera.right,
      up = camera.up;

  V3 view(V3 v) {
    final p = v - eye;
    return V3(p.dot(right), p.dot(up), p.dot(forward));
  }

  Offset project(V3 p) => Offset(
    viewport.center.dx + p.x * camera.focal / p.z,
    viewport.center.dy - p.y * camera.focal / p.z,
  );
}
