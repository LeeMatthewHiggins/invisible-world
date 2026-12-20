import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../geometry.dart';
import 'canvas_surface.dart';
import 'palette.dart';

mixin PlaygroundPainting on SceneCanvas {
  void drawPlayground() {
    final bottom = viewport.height - 65;
    canvas.drawRect(
      Rect.fromLTWH(0, 76, viewport.width, bottom - 76),
      Paint()..color = const Color(0xff102131),
    );
    final area = Rect.fromLTWH(
      0,
      76,
      viewport.width,
      math.max(200, bottom - 76),
    );
    final target = model.auditView
        ? const V3(0, 1, 0)
        : model.followCamera
        ? model.world.player + const V3(0, 1.1, 0)
        : V3(model.world.player.x * .08, 1.0, model.world.player.z * .04);
    final radius = model.followCamera ? model.zoom * .55 : model.zoom;
    final eye =
        target +
        V3(
          math.sin(model.yaw) * math.cos(model.pitch) * radius,
          math.sin(model.pitch) * radius,
          math.cos(model.yaw) * math.cos(model.pitch) * radius,
        );
    final camera = Camera3(
      eye,
      target,
      focal: math.min(viewport.width * .99, area.height * 1.37),
    );
    model.stats = renderer.draw(
      canvas,
      area,
      model.world.faces,
      camera,
      model.mode,
    );
    final margin = compact ? 16.0 : 24.0;
    if (model.mode == RenderMode.qi) {
      final legendY = compact ? 190.0 : 148.0;
      text(
        '0 visible',
        viewport.width - margin - 222,
        legendY,
        size: 11,
        color: mint,
      );
      text(
        '1 hidden',
        viewport.width - margin - 150,
        legendY,
        size: 11,
        color: qiColor(1),
      );
      text(
        '2+ hidden',
        viewport.width - margin - 77,
        legendY,
        size: 11,
        color: qiColor(2),
      );
    }
    final badge = Rect.fromLTWH(margin, 100, 106, 36);
    rect(badge, const Color(0xe6101d2c), radius: 18);
    canvas.drawCircle(
      Offset(badge.left + 20, badge.center.dy),
      8,
      Paint()..color = const Color(0xffffd66b),
    );
    canvas.drawLine(
      Offset(badge.left + 20, badge.center.dy - 4),
      Offset(badge.left + 20, badge.center.dy + 4),
      Paint()
        ..color = const Color(0xffaf7b35)
        ..strokeWidth = 2,
    );
    text(
      '${model.world.collectedCoins} / ${model.world.totalCoins}',
      badge.left + 37,
      badge.top + 9,
      size: 14,
      weight: FontWeight.w700,
    );

    if (model.world.won) {
      final success = Rect.fromCenter(
        center: Offset(viewport.width / 2, 236),
        width: 184,
        height: 38,
      );
      rect(success, ink);
      star(
        Offset(success.left + 20, success.center.dy),
        10,
        const Color(0xffffd66b),
      );
      text(
        'STAR COLLECTED',
        success.left + 38,
        success.top + 11,
        size: 12,
        color: mint,
        weight: FontWeight.w700,
      );
    }
  }

  void star(Offset center, double r, Color color) {
    final p = Path();
    for (var i = 0; i < 10; i++) {
      final a = -math.pi / 2 + i * math.pi / 5;
      final rr = i.isEven ? r : r * .46;
      final x = center.dx + math.cos(a) * rr, y = center.dy + math.sin(a) * rr;
      if (i == 0) {
        p.moveTo(x, y);
      } else {
        p.lineTo(x, y);
      }
    }
    p.close();
    canvas.drawPath(p, Paint()..color = color);
  }
}
