import 'package:flutter/material.dart';
import 'dart:math' as math;
import '../demo_model.dart';
import '../renderer.dart';
import 'control_layout.dart';
import 'palette.dart';

abstract class SceneCanvas extends CustomPainter {
  SceneCanvas(this.model) : super(repaint: model);
  final DemoModel model;
  final renderer = CanvasRenderer();
  late Canvas canvas;
  late Size viewport;
  late DemoLayout layout;
  bool get compact => viewport.width < 800;
  double text(
    String value,
    double x,
    double y, {
    double size = 14,
    Color color = white,
    FontWeight weight = FontWeight.w400,
    double width = 1000,
    double spacing = 0,
    double height = 1.35,
  }) {
    final p = TextPainter(
      text: TextSpan(
        text: value,
        style: TextStyle(
          fontFamily: 'Roboto',
          fontSize: size,
          fontWeight: weight,
          color: color,
          letterSpacing: spacing,
          height: height,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 10,
    )..layout(maxWidth: math.max(1, width));
    p.paint(canvas, Offset(x, y));
    final measuredHeight = p.height;
    p.dispose();
    return measuredHeight;
  }

  void rect(Rect r, Color color, {double radius = 12, Color? border}) {
    final rr = RRect.fromRectAndRadius(r, Radius.circular(radius));
    canvas.drawRRect(rr, Paint()..color = color);
    if (border != null) {
      canvas.drawRRect(
        rr,
        Paint()
          ..color = border
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }
  }

  void button(
    String label,
    Rect r, {
    bool selected = false,
    Color? fill,
    double font = 13,
  }) {
    final hover = r.contains(model.hover);
    rect(
      r,
      fill ??
          (selected
              ? mint
              : hover
              ? const Color(0xff294154)
              : panel),
      radius: 8,
      border: selected ? null : line,
    );
    final p = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          fontFamily: 'Roboto',
          fontSize: font,
          fontWeight: FontWeight.w600,
          color: selected ? ink : white,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    p.paint(
      canvas,
      Offset(r.center.dx - p.width / 2, r.center.dy - p.height / 2),
    );
    p.dispose();
  }

  void rule(double x, double y, double w) {
    canvas.drawLine(
      Offset(x, y),
      Offset(x + w, y),
      Paint()
        ..color = line
        ..strokeWidth = 1,
    );
  }

  void label(String t, double x, double y, {Color color = muted}) => text(
    t,
    x,
    y,
    size: 11,
    color: color,
    weight: FontWeight.w600,
    spacing: 1.6,
  );
  void cubeIcon(Offset p, double r) {
    final path = Path()
      ..moveTo(p.dx, p.dy - r)
      ..lineTo(p.dx + r, p.dy - r * .5)
      ..lineTo(p.dx + r, p.dy + r * .5)
      ..lineTo(p.dx, p.dy + r)
      ..lineTo(p.dx - r, p.dy + r * .5)
      ..lineTo(p.dx - r, p.dy - r * .5)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..color = mint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );
    canvas.drawLine(
      p,
      Offset(p.dx, p.dy + r),
      Paint()
        ..color = mint
        ..strokeWidth = 1.8,
    );
    canvas.drawLine(
      p,
      Offset(p.dx - r, p.dy - r * .5),
      Paint()
        ..color = mint
        ..strokeWidth = 1.8,
    );
    canvas.drawLine(
      p,
      Offset(p.dx + r, p.dy - r * .5),
      Paint()
        ..color = mint
        ..strokeWidth = 1.8,
    );
  }
}
