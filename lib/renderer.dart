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
    faces = [
      for (final f in faces)
        if (f.doubleSided &&
            f.normal.dot(camera.position - f.vertices.first) < 0)
          Face3(
            f.vertices.reversed.toList(),
            holes: [for (final h in f.holes) h.reversed.toList()],
            tag: f.tag,
          )
        else
          f,
    ];
    canvas.save();
    canvas.clipRect(viewport);
    var projectedFaces = 0;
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
      projectedFaces++;
    }

    final visibility = mode == RenderMode.wireframe
        ? null
        : QuantitativeVisibility(faces, eye);
    // The visibility engine already builds exact material-edge adjacency.
    // Reuse it instead of formatting/rebuilding the same topology twice more.
    final Iterable<List<OrientedEdge>> adjacency;
    if (visibility != null) {
      adjacency = visibility.materialEdges;
    } else {
      final wireEdges = <String, List<OrientedEdge>>{};
      for (final face in faces) {
        for (final loop in face.boundaries) {
          for (var i = 0; i < loop.length; i++) {
            final a = loop[i], b = loop[(i + 1) % loop.length];
            wireEdges.putIfAbsent(
              edgeKey(a, b),
              () => [OrientedEdge(a, b, face, false)],
            );
          }
        }
      }
      adjacency = wireEdges.values;
    }
    final edges = <_Edge>[];
    for (final adjacent in adjacency) {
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
      edges.add(_Edge(a, b, start, end));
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
      faces: projectedFaces,
      edges: edges.length,
      visible: visible,
      hidden: hidden,
    );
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
