import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../demo_model.dart';
import '../geometry.dart';
import 'canvas_surface.dart';
import 'control_layout.dart';
import 'palette.dart';
import '../lab.dart';
import '../renderer.dart';

mixin LessonPainting on SceneCanvas {
  Camera3 labCamera(Rect area) {
    final radius = model.zoom;
    final target = const V3(0, 0, 1);
    return Camera3.orbit(
      target: target,
      yaw: model.yaw,
      pitch: model.pitch,
      radius: radius,
      focal: math.min(area.width * .95, area.height * 2.7),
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
    final trace = QuantitativeVisibility(
      faces,
      camera.position,
    ).trace(probeStart, probeEnd);
    _probeEdge(camera, area, trace.spans);
    _diagramCaption(l);
    _inspector(l, trace);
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

  void _inspector(LessonLayout l, QiTrace trace) {
    final left = l.left, width = l.width;
    final inspector = l.inspector;
    rect(inspector, const Color(0xff112232), border: line);
    final count =
        trace.spans
            .where(
              (e) =>
                  model.probe >= e.start - 1e-8 && model.probe <= e.end + 1e-8,
            )
            .firstOrNull
            ?.count ??
        0;
    label('EDGE A–B', left + 18, inspector.top + 15);
    text(
      _inspectorDescription(trace),
      left + 20,
      inspector.top + 36,
      size: 11,
      color: muted,
      width: width - 40,
    );
    text(
      'QI = $count',
      left + width - 85,
      inspector.top + 12,
      size: 19,
      color: qiColor(count),
      weight: FontWeight.w700,
    );
    _probeTrack(l.probeRect, trace.spans);
    text(
      count == 0
          ? 'Visible · no sheet in front'
          : 'Hidden · $count ${count == 1 ? 'sheet' : 'sheets'} in front',
      left + 20,
      inspector.bottom - 23,
      size: 11,
      color: muted,
    );
  }

  String _inspectorDescription(QiTrace trace) {
    if (model.tab == DemoTab.paper && model.paperStep != PaperLesson.contours) {
      return 'Drag the white probe to read the count.';
    }
    final changes = trace.crossings.isEmpty
        ? 'none'
        : trace.crossings
              .map((e) => e.change > 0 ? '+${e.change}' : '${e.change}')
              .join('  ');
    return 'Start ${trace.seed}  ·  changes $changes';
  }

  void _probeTrack(Rect track, List<QiSpan> spans) {
    for (final span in spans) {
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
        455,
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
