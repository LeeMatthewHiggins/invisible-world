import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../demo_model.dart';
import '../geometry.dart';
import 'canvas_surface.dart';
import 'control_layout.dart';
import 'lab_inspection.dart';
import 'palette.dart';
import '../lab.dart';
import '../renderer.dart';

mixin LessonPainting on SceneCanvas {
  bool get _inspectContours =>
      model.tab == DemoTab.lab || model.paperStep == PaperLesson.contours;

  Camera3 labCamera(Rect area) {
    final radius = model.zoom;
    final target = const V3(0, 0, 1);
    final heightScale = model.scene == LabScene.concaveSolid ? 2.15 : 2.7;
    return Camera3.orbit(
      target: target,
      yaw: model.yaw,
      pitch: model.pitch,
      radius: radius,
      focal: math.min(area.width * .95, area.height * heightScale),
    );
  }

  void drawLab() {
    _labBackground();
    final l = layout.lesson!;
    _lessonHeading(l);
    final area = l.diagram;
    final camera = labCamera(area);
    final faces = labScene(model.scene);
    model.stats = renderer.draw(canvas, area, faces, camera, model.mode);
    final engine = QuantitativeVisibility(faces, camera.position);
    final trace = engine.trace(
      probeStart,
      probeEnd,
      inspectContours: _inspectContours,
    );
    final inspection = LabInspection(trace, model.probe);
    if (_inspectContours) _selectedContours(camera, area, engine, inspection);
    _probeEdge(camera, area, trace.spans);
    _diagramCaption(l);
    _inspector(l, inspection);
  }

  void _labBackground() {
    final top = 76.0, bottom = viewport.height - 65;
    final side = compact ? 0.0 : 330.0;
    canvas.drawRect(
      Rect.fromLTWH(side, top, viewport.width - side, bottom - top),
      Paint()..color = const Color(0xff102131),
    );
    if (!compact) labSidebar();
  }

  void _lessonHeading(LessonLayout l) {
    text(
      l.heading,
      l.left,
      102,
      size: compact ? 25 : 30,
      weight: FontWeight.w700,
      width: l.width,
    );
    text(
      l.description,
      l.left,
      l.descriptionY,
      size: compact ? 13 : 14,
      color: muted,
      width: l.width,
      height: 1.5,
    );
  }

  void _probeEdge(Camera3 camera, Rect area, List<QiSpan> spans) {
    final a = camera.project(probeStart, area),
        b = camera.project(probeEnd, area);
    if (a == null || b == null) return;
    for (final span in spans) {
      _probeSpan(camera, area, span);
    }
    text('A', a.dx - 22, a.dy - 9, size: 13, color: muted);
    text('B', b.dx + 12, b.dy - 9, size: 13, color: muted);
    final p = camera.project(
      probeStart + (probeEnd - probeStart) * model.probe,
      area,
    );
    if (p != null) _probeMarker(p);
  }

  void _probeSpan(Camera3 camera, Rect area, QiSpan span) {
    if (model.mode == RenderMode.hiddenLine && span.count > 0) return;
    final start = camera.project(
      probeStart + (probeEnd - probeStart) * span.start,
      area,
    );
    final end = camera.project(
      probeStart + (probeEnd - probeStart) * span.end,
      area,
    );
    if (start != null && end != null) {
      canvas.drawLine(
        start,
        end,
        Paint()
          ..color = qiColor(span.count)
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  void _probeMarker(Offset p) {
    canvas.drawCircle(p, 9, Paint()..color = ink);
    canvas.drawCircle(p, 5, Paint()..color = white);
    canvas.drawLine(
      p + const Offset(0, 12),
      p + const Offset(0, 35),
      Paint()..color = muted,
    );
    text('PROBE', p.dx - 20, p.dy + 39, size: 10, color: white, spacing: 1);
  }

  void _diagramCaption(LessonLayout l) {
    if (model.scene == LabScene.empty) {
      text(
        'Nothing is in front of this edge.',
        l.diagram.center.dx - 110,
        l.diagram.center.dy - 65,
        size: 14,
        color: muted,
      );
    }
    label(
      compact ? 'DRAG TO ORBIT' : 'DRAG TO ORBIT  /  SCROLL TO ZOOM',
      l.left,
      l.diagramBottom - 8,
    );
  }

  void _inspector(LessonLayout l, LabInspection inspection) {
    final left = l.left, width = l.width;
    final inspector = l.inspector;
    rect(inspector, const Color(0xff112232), border: line);
    final count = inspection.span.count;
    label(
      'A–B · SPAN ${inspection.spanIndex + 1}/${inspection.trace.spans.length}',
      left + 18,
      inspector.top + 15,
    );
    text(
      'QI = $count',
      left + width - 85,
      inspector.top + 12,
      size: 19,
      color: qiColor(count),
      weight: FontWeight.w700,
    );
    if (!_inspectContours) {
      text(
        'Drag the white probe to read the count.',
        left + 20,
        inspector.top + 36,
        size: 11,
        color: muted,
        width: width - 40,
      );
    }
    _probeTrack(l.probeRect, inspection);
    text(
      _inspectContours
          ? _eventDescription(inspection)
          : count == 0
          ? 'Visible · no sheet in front'
          : 'Hidden · $count ${count == 1 ? 'sheet' : 'sheets'} in front',
      left + 20,
      inspector.bottom - 23,
      size: 11,
      color: _inspectContours && inspection.event != null
          ? _contourColor
          : muted,
      width: width - 40,
    );
  }

  String _eventDescription(LabInspection inspection) {
    final event = inspection.event;
    if (event == null) {
      return 'No crossings · QI stays ${inspection.span.count}';
    }
    final contours = event.contours.map((c) => 'C${c.index + 1}').join(' + ');
    return '$contours · ${_signed(event.change)} · QI ${inspection.before} to ${inspection.after}';
  }

  String _signed(int change) => change > 0 ? '+$change' : '$change';

  void _probeTrack(Rect track, LabInspection inspection) {
    for (final span in inspection.trace.spans) {
      rect(
        Rect.fromLTRB(
          track.left + track.width * span.start,
          track.top,
          track.left + track.width * span.end,
          track.bottom,
        ),
        qiColor(span.count),
        radius: 2,
      );
      if ((span.end - span.start) * track.width > 34) {
        text(
          '${span.count}',
          track.left + track.width * (span.start + span.end) / 2 - 4,
          track.bottom + 8,
          size: 12,
          color: qiColor(span.count),
          weight: FontWeight.w700,
        );
      }
    }
    if (_inspectContours) _crossingTicks(track, inspection);
    final selected = inspection.span;
    canvas.drawRect(
      Rect.fromLTRB(
        track.left + track.width * selected.start,
        track.top,
        track.left + track.width * selected.end,
        track.bottom,
      ),
      Paint()
        ..color = white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    canvas.drawCircle(
      Offset(track.left + track.width * model.probe, track.center.dy),
      10,
      Paint()..color = white,
    );
    canvas.drawCircle(
      Offset(track.left + track.width * model.probe, track.center.dy),
      4,
      Paint()..color = ink,
    );
  }

  void _crossingTicks(Rect track, LabInspection inspection) {
    for (var i = 0; i < inspection.trace.crossings.length; i++) {
      final event = inspection.trace.crossings[i];
      final x = track.left + track.width * event.t;
      final color = i == inspection.eventIndex ? _contourColor : muted;
      canvas.drawLine(
        Offset(x, track.top - 5),
        Offset(x, track.bottom),
        Paint()..color = color,
      );
      text(
        _signed(event.change),
        x - 7,
        track.top - 23,
        size: 11,
        color: color,
      );
    }
  }

  static const _contourColor = Color(0xffffd66b);

  void _selectedContours(
    Camera3 camera,
    Rect area,
    QuantitativeVisibility engine,
    LabInspection inspection,
  ) {
    final event = inspection.event;
    if (event == null) return;
    canvas.save();
    canvas.clipRect(area);
    for (final contour in event.contours) {
      final direction = contour.b - contour.a;
      final spans = engine
          .trace(contour.a, contour.b, reuseEndpoint: false)
          .spans;
      for (final span in spans) {
        final start = camera.project(contour.a + direction * span.start, area);
        final end = camera.project(contour.a + direction * span.end, area);
        if (start == null || end == null) continue;
        _contourSegment(start, end, hidden: span.count > 0);
      }
      final midpoint = camera.project(contour.a + direction * .5, area);
      if (midpoint != null) {
        text(
          'C${contour.index + 1}',
          midpoint.dx + 7,
          midpoint.dy - 16,
          size: 11,
          color: _contourColor,
        );
      }
    }
    final crossing = camera.project(
      probeStart + (probeEnd - probeStart) * event.t,
      area,
    );
    if (crossing != null) {
      canvas.drawCircle(
        crossing,
        7,
        Paint()
          ..color = _contourColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
    canvas.restore();
  }

  void _contourSegment(Offset start, Offset end, {required bool hidden}) {
    final paint = Paint()
      ..color = _contourColor
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    if (!hidden) {
      canvas.drawLine(start, end, paint);
      return;
    }
    final direction = end - start, length = direction.distance;
    for (var at = 0.0; at < length; at += 12) {
      canvas.drawLine(
        start + direction * (at / length),
        start + direction * (math.min(at + 6, length) / length),
        paint,
      );
    }
  }

  void labSidebar() {
    canvas.drawRect(
      Rect.fromLTWH(0, 76, 330, viewport.height - 141),
      Paint()..color = ink,
    );
    canvas.drawLine(
      const Offset(329, 76),
      Offset(329, viewport.height - 65),
      Paint()..color = line,
    );
    label('ARTHUR APPEL · 1967', 28, 108, color: mint);
    text(
      model.tab == DemoTab.paper
          ? 'The Notion of\nQuantitative Invisibility\nand the Machine\nRendering of Solids'
          : 'Which parts of an\nedge are hidden?',
      28,
      143,
      size: model.tab == DemoTab.paper ? 23 : 27,
      weight: FontWeight.w700,
      width: 274,
      height: 1.3,
    );
    if (viewport.height > 680) {
      text(
        _sidebarDescription(),
        28,
        model.tab == DemoTab.paper ? 455 : 497,
        size: 14,
        color: muted,
        width: 274,
        height: 1.6,
      );
    }
  }

  String _sidebarDescription() => model.tab == DemoTab.paper
      ? [
          'Appel studies line drawings of solids with planar faces. Visibility belongs to parts of an edge, not always the whole edge.',
          'Count sheets facing the eye. The back face of a box does not add another count.',
          'A contour separates a front-facing face from a back-facing face. Even a hidden contour can change QI.',
        ][model.paperStep.index]
      : 'Passing behind a nearer contour can change the count, even when that contour is hidden.';
}
