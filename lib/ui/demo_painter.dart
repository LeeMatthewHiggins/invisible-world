import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import '../demo_model.dart';
import 'canvas_surface.dart';
import 'control_layout.dart';
import 'palette.dart';
import 'playground_painter.dart';
import 'lesson_painter.dart';
import 'chrome_painter.dart';

class DemoPainter extends SceneCanvas
    with PlaygroundPainting, LessonPainting, ChromePainting {
  DemoPainter(super.model);
  @override
  void paint(Canvas target, Size size) {
    canvas = target;
    viewport = size;
    layout = DemoLayout(model, size);
    canvas.drawRect(Offset.zero & viewport, Paint()..color = ink);
    if (model.tab == DemoTab.playground) {
      drawPlayground();
    } else {
      drawLab();
    }
    header();
    footer();
    if (model.help) helpOverlay();
    for (final control in layout.controls) {
      button(
        control.label,
        control.rect,
        selected: control.selected,
        fill: control.fill,
        font: control.font,
      );
    }
  }

  @override
  bool shouldRepaint(DemoPainter oldDelegate) => true;
  @override
  SemanticsBuilderCallback get semanticsBuilder =>
      (Size size) => DemoLayout(model, size).controls
          .map(
            (hit) => CustomPainterSemantics(
              rect: hit.rect,
              properties: SemanticsProperties(
                label: hit.label,
                button: true,
                onTap: hit.action,
                textDirection: TextDirection.ltr,
              ),
            ),
          )
          .toList();
  @override
  bool shouldRebuildSemantics(DemoPainter oldDelegate) => true;
}
