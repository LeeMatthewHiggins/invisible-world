import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../geometry.dart';
import 'canvas_surface.dart';
import 'palette.dart';
import 'dart:ui' as ui;

mixin PlaygroundPainting on SceneCanvas {
  void cloud(double x, double y, double scale) {
    final paint = Paint()..color = const Color(0xaaffffff);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(x, y),
        width: 116 * scale,
        height: 22 * scale,
      ),
      paint,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(x - 19 * scale, y - 10 * scale),
        width: 52 * scale,
        height: 38 * scale,
      ),
      paint,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(x + 16 * scale, y - 19 * scale),
        width: 59 * scale,
        height: 49 * scale,
      ),
      paint,
    );
  }

  void drawPlayground() {
    final bottom = viewport.height - 65;
    final shaded = model.mode == RenderMode.shaded;
    final sky = Rect.fromLTWH(0, 76, viewport.width, bottom - 76);
    final background = Paint()..color = const Color(0xff102131);
    if (shaded) {
      background.shader = ui.Gradient.linear(
        const Offset(0, 76),
        Offset(0, bottom),
        [const Color(0xff9edce4), const Color(0xffe6f4d8)],
      );
    }
    canvas.drawRect(sky, background);
    if (shaded) {
      canvas.drawCircle(
        Offset(viewport.width * .78, 180),
        53,
        Paint()..color = const Color(0x33fffce4),
      );
      canvas.drawCircle(
        Offset(viewport.width * .78, 180),
        34,
        Paint()..color = const Color(0x99fffce4),
      );
      cloud(viewport.width * .36 + math.sin(model.time * .06) * 20, 210, .85);
      cloud(viewport.width * .83 + math.sin(model.time * .08) * 30, 280, 1.3);
      cloud(viewport.width * .12, 355, .7);
      final horizon = bottom * .67;
      final waves = Path()..moveTo(0, horizon);
      for (double x = 0; x <= viewport.width; x += 50) {
        waves.lineTo(x, horizon + math.sin(x * .008) * 14);
      }
      waves.lineTo(
        viewport.width,
        horizon + math.sin(viewport.width * .008) * 14,
      );
      waves.lineTo(viewport.width, bottom);
      waves.lineTo(0, bottom);
      waves.close();
      canvas.drawPath(waves, Paint()..color = const Color(0xffa5dddc));
      for (var i = 0; i < 16; i++) {
        final x = (i * 173.0 + model.time * 3) % viewport.width;
        final y = horizon + 35 + (i % 5) * 30;
        canvas.drawLine(
          Offset(x, y),
          Offset(x + 30 + (i % 3) * 15, y),
          Paint()
            ..color = const Color(0x55ffffff)
            ..strokeWidth = 2
            ..strokeCap = StrokeCap.round,
        );
      }
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(viewport.width * .54, bottom * .84),
          width: viewport.width * .45,
          height: 54,
        ),
        Paint()
          ..color = const Color(0x1870a8a2)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 20),
      );
    }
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
    final worldFaces = model.world.faces;
    if (shaded && eye.y > .1) {
      // The meadow and its pond/path decals share a known support plane.
      // Paint those layers by height before the solids above them. This avoids
      // mean-depth painter artifacts between almost coplanar, broad polygons.
      bool floor(Face3 f) =>
          f.normal.y > .999 && f.vertices.every((v) => v.y >= 0 && v.y < .06);
      final floorFaces = worldFaces.where(floor).toList()
        ..sort((a, b) => a.center.y.compareTo(b.center.y));
      final layers = <double, List<Face3>>{};
      for (final f in floorFaces) {
        layers.putIfAbsent(f.center.y, () => []).add(f);
      }
      var painted = 0;
      for (final layer in layers.values) {
        painted += renderer.draw(canvas, area, layer, camera, model.mode).faces;
      }
      final rest = renderer.draw(
        canvas,
        area,
        worldFaces.where((f) => !floor(f)).toList(),
        camera,
        model.mode,
      );
      model.stats = RenderStats(faces: painted + rest.faces);
    } else {
      model.stats = renderer.draw(canvas, area, worldFaces, camera, model.mode);
    }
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
