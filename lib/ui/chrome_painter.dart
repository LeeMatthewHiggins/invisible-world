import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../demo_model.dart';
import 'canvas_surface.dart';
import 'palette.dart';

mixin ChromePainting on SceneCanvas {
  void header() {
    canvas.drawRect(
      Rect.fromLTWH(0, 0, viewport.width, 76),
      Paint()..color = ink,
    );
    rule(0, 75, viewport.width);
    cubeIcon(const Offset(38, 37), 14);
    text('INVISIBLE', 62, 18, size: 15, weight: FontWeight.w800, spacing: 2);
    text('WORLD', 62, 39, size: 12, color: muted, spacing: 4);
  }

  void footer() {
    final y = viewport.height - 65;
    canvas.drawRect(
      Rect.fromLTWH(0, y, viewport.width, 65),
      Paint()..color = ink,
    );
    rule(0, y, viewport.width);
    if (model.tab != DemoTab.playground) {
      text('Appel · 1967', 20, y + 25, size: 12, color: muted);
    }
  }

  void helpOverlay() {
    canvas.drawRect(
      Offset.zero & viewport,
      Paint()..color = const Color(0xcc07101b),
    );
    final r = Rect.fromCenter(
      center: viewport.center(Offset.zero),
      width: math.min(490, viewport.width - 32),
      height: 360,
    );
    rect(r, panel, border: line, radius: 20);
    text(
      'Controls',
      r.left + 24,
      r.top + 24,
      size: 22,
      weight: FontWeight.w700,
    );
    text(
      model.tab == DemoTab.playground
          ? 'WASD / arrows · move\nSpace · jump   Shift · run\nDrag · orbit   Scroll · zoom\n\nCollect 8 coins, then reach the star.\n\nV · render mode   C · camera\nP · pause   R · restart'
          : 'Drag · orbit   Scroll · zoom\nMove the white probe to inspect QI.\n\nV · render mode   R · reset\nP · pause   1–3 · switch tabs',
      r.left + 24,
      r.top + 70,
      size: 14,
      color: muted,
      width: r.width - 48,
      height: 1.65,
    );
  }
}
