import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'geometry.dart';
import 'renderer.dart';
import 'lab.dart';
import 'link.dart';
import 'world.dart';

void main() => runApp(const InvisibleWorld());

class InvisibleWorld extends StatefulWidget {
  const InvisibleWorld({super.key});
  @override
  State<InvisibleWorld> createState() => _InvisibleWorldState();
}

class _InvisibleWorldState extends State<InvisibleWorld>
    with SingleTickerProviderStateMixin {
  final model = DemoModel();
  final focus = FocusNode();
  late final Ticker ticker;
  Duration previous = Duration.zero;
  @override
  void initState() {
    super.initState();
    ticker = createTicker((elapsed) {
      final dt = (elapsed - previous).inMicroseconds / 1e6;
      previous = elapsed;
      model.tick(dt);
    })..start();
  }

  @override
  void dispose() {
    ticker.dispose();
    focus.dispose();
    model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Focus(
      focusNode: focus,
      autofocus: true,
      onKeyEvent: (_, event) {
        model.key(event);
        return KeyEventResult.handled;
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.precise,
        onHover: (e) => model.setHover(e.localPosition),
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) {
            focus.requestFocus();
            model.down(e.localPosition, e.pointer);
          },
          onPointerMove: (e) => model.move(e.localPosition, e.pointer),
          onPointerUp: (e) => model.up(e.localPosition, e.pointer),
          onPointerCancel: (e) => model.cancel(e.pointer),
          onPointerSignal: (e) {
            if (e is PointerScrollEvent) {
              model.zoom = (model.zoom + e.scrollDelta.dy * .012).clamp(8, 38);
              model.refresh();
            }
          },
          child: CustomPaint(painter: DemoPainter(model), size: Size.infinite),
        ),
      ),
    ),
  );
}

class Hit {
  final Rect rect;
  final VoidCallback action;
  final String label;
  final LogicalKeyboardKey? hold;
  Hit(this.rect, this.action, this.label, {this.hold});
}

class DemoModel extends ChangeNotifier {
  DemoModel({Uri? initialUri}) {
    final query = (initialUri ?? Uri.base).queryParameters;
    if (query['tab'] == 'paper') {
      selectTab(2);
    } else if (query['view'] == 'underside') {
      inspectUnderside();
    }
  }
  void refresh() => notifyListeners();
  int tab = 0, scene = 2, paperStep = 0;
  final world = World();
  bool followCamera = false;
  bool auditView = false;
  final touchKeys = <int, LogicalKeyboardKey>{};
  RenderMode mode = RenderMode.shaded;
  bool paused = false, help = false, autoOrbit = false;
  double time = 0, fps = 60, yaw = .42, pitch = .62, zoom = 29, probe = .5;
  final keys = <LogicalKeyboardKey>{};
  final hits = <Hit>[];
  Rect probeRect = Rect.zero;
  Offset hover = Offset.zero;
  Offset? drag;
  Hit? pressed;
  int? dragPointer;
  bool sliding = false;
  RenderStats stats = const RenderStats();
  void tick(double elapsedSeconds) {
    if (elapsedSeconds <= 0 || !elapsedSeconds.isFinite || paused) return;
    // Measure the actual frame interval. Clamping before this calculation
    // hid slow frames by reporting at least 20 fps. Only simulation is capped.
    fps = fps * .95 + (1 / elapsedSeconds) * .05;
    final dt = elapsedSeconds.clamp(0.0, .05);
    time += dt;
    if (autoOrbit) yaw += dt * .22;
    if (tab == 0) {
      final ix =
          (keys.contains(LogicalKeyboardKey.keyD) ||
                  keys.contains(LogicalKeyboardKey.arrowRight)
              ? 1.0
              : 0) -
          (keys.contains(LogicalKeyboardKey.keyA) ||
                  keys.contains(LogicalKeyboardKey.arrowLeft)
              ? 1.0
              : 0);
      final iz =
          (keys.contains(LogicalKeyboardKey.keyW) ||
                  keys.contains(LogicalKeyboardKey.arrowUp)
              ? 1.0
              : 0) -
          (keys.contains(LogicalKeyboardKey.keyS) ||
                  keys.contains(LogicalKeyboardKey.arrowDown)
              ? 1.0
              : 0);
      world.update(
        dt,
        ix * math.cos(yaw) - iz * math.sin(yaw),
        -ix * math.sin(yaw) - iz * math.cos(yaw),
        jump: keys.contains(LogicalKeyboardKey.space),
        sprint:
            keys.contains(LogicalKeyboardKey.shiftLeft) ||
            keys.contains(LogicalKeyboardKey.shiftRight),
      );
    }
    notifyListeners();
  }

  void setHover(Offset position) {
    if (position == hover) return;
    // Paused scenes no longer repaint continuously. A control's hover change
    // is an explicit invalidation; moving over the scene itself needs none.
    final changed = hits.any(
      (hit) => hit.rect.contains(position) != hit.rect.contains(hover),
    );
    hover = position;
    if (changed) notifyListeners();
  }

  void selectTab(int value) {
    tab = value;
    mode = tab == 0 ? RenderMode.shaded : RenderMode.qi;
    if (tab == 2) {
      scene = paperStep == 0 ? 1 : 2;
      mode = paperStep == 0 ? RenderMode.wireframe : RenderMode.qi;
    }
    resetCamera();
    notifyListeners();
  }

  void selectPaperStep(int value) {
    paperStep = value;
    scene = value == 0 ? 1 : 2;
    mode = value == 0 ? RenderMode.wireframe : RenderMode.qi;
    probe = .5;
    resetCamera();
    notifyListeners();
  }

  void resetCamera() {
    auditView = false;
    followCamera = false;
    yaw = tab == 0 ? 0.42 : 0;
    pitch = tab == 0 ? 0.62 : 0.12;
    zoom = tab == 0 ? 29 : 14;
    autoOrbit = false;
  }

  void inspectUnderside() {
    tab = 0;
    mode = RenderMode.hiddenLine;
    pitch = -.35;
    yaw = 0.09599310885968812;
    zoom = 29;
    paused = true;
    followCamera = false;
    auditView = true;
    autoOrbit = false;
    notifyListeners();
  }

  void reset() {
    resetCamera();
    if (tab == 0) world.reset();
    probe = .5;
    paused = false;
    notifyListeners();
  }

  void key(KeyEvent event) {
    final k = event.logicalKey;
    if (event is KeyUpEvent) {
      keys.remove(k);
      return;
    }
    keys.add(k);
    if (event is! KeyDownEvent) return;
    if (k == LogicalKeyboardKey.digit1) selectTab(0);
    if (k == LogicalKeyboardKey.digit2) selectTab(1);
    if (k == LogicalKeyboardKey.digit3) selectTab(2);
    if (k == LogicalKeyboardKey.keyR) reset();
    if (k == LogicalKeyboardKey.keyP) paused = !paused;
    if (k == LogicalKeyboardKey.keyC && tab == 0) followCamera = !followCamera;
    if (k == LogicalKeyboardKey.keyV) {
      mode = RenderMode.values[(mode.index + 1) % 4];
    }
    if (k == LogicalKeyboardKey.escape) help = false;
    notifyListeners();
  }

  void down(Offset p, int pointer) {
    if (probeRect.inflate(15).contains(p)) {
      sliding = true;
      dragPointer = pointer;
      setProbe(p);
      return;
    }
    for (final hit in hits.reversed) {
      if (hit.rect.contains(p)) {
        if (hit.hold != null) {
          touchKeys[pointer] = hit.hold!;
          keys.add(hit.hold!);
          return;
        }
        pressed = hit;
        dragPointer = pointer;
        return;
      }
    }
    drag = p;
    dragPointer = pointer;
  }

  void move(Offset p, int pointer) {
    if (pointer != dragPointer) return;
    if (sliding) {
      setProbe(p);
      return;
    }
    if (drag != null) {
      final d = p - drag!;
      yaw -= d.dx * .006;
      pitch = (pitch + d.dy * .005).clamp(-.35, 1.15);
      autoOrbit = false;
      drag = p;
      notifyListeners();
    }
  }

  void up(Offset p, int pointer) {
    if (touchKeys.containsKey(pointer)) {
      keys.remove(touchKeys.remove(pointer));
      return;
    }
    if (pointer != dragPointer) return;
    if (pressed != null && pressed!.rect.contains(p)) {
      pressed!.action();
    }
    cancel(pointer);
    notifyListeners();
  }

  void cancel(int pointer) {
    if (touchKeys.containsKey(pointer)) keys.remove(touchKeys.remove(pointer));
    if (pointer == dragPointer) {
      pressed = null;
      drag = null;
      sliding = false;
      dragPointer = null;
    }
  }

  void setProbe(Offset p) {
    probe = ((p.dx - probeRect.left) / probeRect.width).clamp(.001, .999);
    notifyListeners();
  }
}

class DemoPainter extends CustomPainter {
  DemoPainter(this.m) : super(repaint: m);
  final DemoModel m;
  final renderer = CanvasRenderer();
  late Canvas c;
  late Size s;
  static const ink = Color(0xff101d2c),
      panel = Color(0xff192a3c),
      muted = Color(0xff8fa7b9),
      mint = Color(0xff88efd0),
      white = Color(0xffeef6f7),
      line = Color(0xff304254);
  bool get compact => s.width < 800;
  @override
  void paint(Canvas canvas, Size size) {
    c = canvas;
    s = size;
    m.hits.clear();
    m.probeRect = Rect.zero;
    c.drawRect(Offset.zero & s, Paint()..color = ink);
    if (m.tab == 0) {
      drawPlayground();
    } else {
      drawLab();
    }
    header();
    footer();
    if (m.help) helpOverlay();
  }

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
    p.paint(c, Offset(x, y));
    return p.height;
  }

  void rect(Rect r, Color color, {double radius = 12, Color? border}) {
    final rr = RRect.fromRectAndRadius(r, Radius.circular(radius));
    c.drawRRect(rr, Paint()..color = color);
    if (border != null) {
      c.drawRRect(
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
    Rect r,
    VoidCallback action, {
    bool selected = false,
    Color? fill,
    double font = 13,
    LogicalKeyboardKey? hold,
  }) {
    final hover = r.contains(m.hover);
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
    p.paint(c, Offset(r.center.dx - p.width / 2, r.center.dy - p.height / 2));
    m.hits.add(Hit(r, action, label, hold: hold));
  }

  void rule(double x, double y, double w) {
    c.drawLine(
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
    c.drawPath(
      path,
      Paint()
        ..color = mint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );
    c.drawLine(
      p,
      Offset(p.dx, p.dy + r),
      Paint()
        ..color = mint
        ..strokeWidth = 1.8,
    );
    c.drawLine(
      p,
      Offset(p.dx - r, p.dy - r * .5),
      Paint()
        ..color = mint
        ..strokeWidth = 1.8,
    );
    c.drawLine(
      p,
      Offset(p.dx + r, p.dy - r * .5),
      Paint()
        ..color = mint
        ..strokeWidth = 1.8,
    );
  }

  void cloud(double x, double y, double scale) {
    final paint = Paint()..color = const Color(0xaaffffff);
    c.drawOval(
      Rect.fromCenter(
        center: Offset(x, y),
        width: 116 * scale,
        height: 22 * scale,
      ),
      paint,
    );
    c.drawOval(
      Rect.fromCenter(
        center: Offset(x - 19 * scale, y - 10 * scale),
        width: 52 * scale,
        height: 38 * scale,
      ),
      paint,
    );
    c.drawOval(
      Rect.fromCenter(
        center: Offset(x + 16 * scale, y - 19 * scale),
        width: 59 * scale,
        height: 49 * scale,
      ),
      paint,
    );
  }

  void drawPlayground() {
    final bottom = s.height - 65;
    final shaded = m.mode == RenderMode.shaded;
    final sky = Rect.fromLTWH(0, 76, s.width, bottom - 76);
    final background = Paint()..color = const Color(0xff102131);
    if (shaded) {
      background.shader = ui.Gradient.linear(
        const Offset(0, 76),
        Offset(0, bottom),
        [const Color(0xff9edce4), const Color(0xffe6f4d8)],
      );
    }
    c.drawRect(sky, background);
    if (shaded) {
      c.drawCircle(
        Offset(s.width * .78, 180),
        53,
        Paint()..color = const Color(0x33fffce4),
      );
      c.drawCircle(
        Offset(s.width * .78, 180),
        34,
        Paint()..color = const Color(0x99fffce4),
      );
      cloud(s.width * .36 + math.sin(m.time * .06) * 20, 210, .85);
      cloud(s.width * .83 + math.sin(m.time * .08) * 30, 280, 1.3);
      cloud(s.width * .12, 355, .7);
      final horizon = bottom * .67;
      final waves = Path()..moveTo(0, horizon);
      for (double x = 0; x <= s.width; x += 50) {
        waves.lineTo(x, horizon + math.sin(x * .008) * 14);
      }
      waves.lineTo(s.width, horizon + math.sin(s.width * .008) * 14);
      waves.lineTo(s.width, bottom);
      waves.lineTo(0, bottom);
      waves.close();
      c.drawPath(waves, Paint()..color = const Color(0xffa5dddc));
      for (var i = 0; i < 16; i++) {
        final x = (i * 173.0 + m.time * 3) % s.width;
        final y = horizon + 35 + (i % 5) * 30;
        c.drawLine(
          Offset(x, y),
          Offset(x + 30 + (i % 3) * 15, y),
          Paint()
            ..color = const Color(0x55ffffff)
            ..strokeWidth = 2
            ..strokeCap = StrokeCap.round,
        );
      }
      c.drawOval(
        Rect.fromCenter(
          center: Offset(s.width * .54, bottom * .84),
          width: s.width * .45,
          height: 54,
        ),
        Paint()
          ..color = const Color(0x1870a8a2)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 20),
      );
    }
    final area = Rect.fromLTWH(0, 76, s.width, math.max(200, bottom - 76));
    final target = m.auditView
        ? const V3(0, 1, 0)
        : m.followCamera
        ? m.world.player + const V3(0, 1.1, 0)
        : V3(m.world.player.x * .08, 1.0, m.world.player.z * .04);
    final radius = m.followCamera ? m.zoom * .55 : m.zoom;
    final eye =
        target +
        V3(
          math.sin(m.yaw) * math.cos(m.pitch) * radius,
          math.sin(m.pitch) * radius,
          math.cos(m.yaw) * math.cos(m.pitch) * radius,
        );
    final camera = Camera3(
      eye,
      target,
      focal: math.min(s.width * .99, area.height * 1.37),
    );
    final worldFaces = m.world.faces;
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
        painted += renderer.draw(c, area, layer, camera, m.mode).faces;
      }
      final rest = renderer.draw(
        c,
        area,
        worldFaces.where((f) => !floor(f)).toList(),
        camera,
        m.mode,
      );
      m.stats = RenderStats(faces: painted + rest.faces);
    } else {
      m.stats = renderer.draw(c, area, worldFaces, camera, m.mode);
    }
    final margin = compact ? 16.0 : 24.0;
    final modeWidth = compact ? 84.0 : 100.0;
    final columns = compact ? 2 : 4;
    final modeX = s.width - margin - columns * modeWidth - (columns - 1) * 6;
    const modes = ['SHADED', 'WIREFRAME', 'VISIBLE ONLY', 'QI COLORS'];
    for (var i = 0; i < modes.length; i++) {
      button(
        modes[i],
        Rect.fromLTWH(
          modeX + (i % columns) * (modeWidth + 6),
          100 + (i ~/ columns) * 42,
          modeWidth,
          36,
        ),
        () {
          m.mode = RenderMode.values[i];
          m.refresh();
        },
        selected: m.mode.index == i,
        font: 10,
      );
    }
    if (m.mode == RenderMode.qi) {
      final legendY = compact ? 190.0 : 148.0;
      text('0 visible', s.width - margin - 222, legendY, size: 11, color: mint);
      text(
        '1 hidden',
        s.width - margin - 150,
        legendY,
        size: 11,
        color: qiColor(1),
      );
      text(
        '2+ hidden',
        s.width - margin - 77,
        legendY,
        size: 11,
        color: qiColor(2),
      );
    }
    final badge = Rect.fromLTWH(margin, 100, 106, 36);
    rect(badge, const Color(0xe6101d2c), radius: 18);
    c.drawCircle(
      Offset(badge.left + 20, badge.center.dy),
      8,
      Paint()..color = const Color(0xffffd66b),
    );
    c.drawLine(
      Offset(badge.left + 20, badge.center.dy - 4),
      Offset(badge.left + 20, badge.center.dy + 4),
      Paint()
        ..color = const Color(0xffaf7b35)
        ..strokeWidth = 2,
    );
    text(
      '${m.world.collectedCoins} / ${m.world.totalCoins}',
      badge.left + 37,
      badge.top + 9,
      size: 14,
      weight: FontWeight.w700,
    );
    if (compact) touchControls(bottom);
    if (m.world.won) {
      final success = Rect.fromCenter(
        center: Offset(s.width / 2, 236),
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
    c.drawPath(p, Paint()..color = color);
  }

  void touchControls(double bottom) {
    const k = LogicalKeyboardKey.space;
    final y = bottom - 65;
    button(
      'W',
      Rect.fromLTWH(64, y - 46, 42, 40),
      () {},
      hold: LogicalKeyboardKey.keyW,
    );
    button(
      'A',
      Rect.fromLTWH(18, y, 42, 40),
      () {},
      hold: LogicalKeyboardKey.keyA,
    );
    button(
      'S',
      Rect.fromLTWH(64, y, 42, 40),
      () {},
      hold: LogicalKeyboardKey.keyS,
    );
    button(
      'D',
      Rect.fromLTWH(110, y, 42, 40),
      () {},
      hold: LogicalKeyboardKey.keyD,
    );
    button(
      'JUMP',
      Rect.fromLTWH(s.width - 102, y - 13, 78, 54),
      () {},
      selected: true,
      hold: k,
    );
  }

  void header() {
    c.drawRect(Rect.fromLTWH(0, 0, s.width, 76), Paint()..color = ink);
    rule(0, 75, s.width);
    cubeIcon(const Offset(38, 37), 14);
    text('INVISIBLE', 62, 18, size: 15, weight: FontWeight.w800, spacing: 2);
    text('WORLD', 62, 39, size: 12, color: muted, spacing: 4);
    final start = compact ? 154.0 : math.max(260.0, s.width / 2 - 180);
    const tabs = ['PLAYGROUND', 'VISIBILITY LAB', 'THE PAPER'];
    for (var i = 0; i < 3; i++) {
      final width = compact ? math.min(96.0, (s.width - 170) / 3 - 6) : 128.0;
      final x = start + i * (width + 6);
      if (x + width > s.width - 10) break;
      button(
        compact ? ['PLAY', 'LAB', 'PAPER'][i] : tabs[i],
        Rect.fromLTWH(x, 21, width, 34),
        () => m.selectTab(i),
        selected: m.tab == i,
        fill: m.tab == i ? mint : ink,
        font: compact ? 11 : 12,
      );
    }
  }

  Camera3 labCamera(Rect area) {
    final radius = m.zoom;
    final target = const V3(0, 0, 1);
    final eye =
        target +
        V3(
          math.sin(m.yaw) * math.cos(m.pitch) * radius,
          math.sin(m.pitch) * radius,
          math.cos(m.yaw) * math.cos(m.pitch) * radius,
        );
    return Camera3(
      eye,
      target,
      focal: math.min(area.width * .95, area.height * 2.7),
    );
  }

  void drawLab() {
    final top = 76.0, bottom = s.height - 65;
    final side = compact ? 0.0 : 330.0;
    c.drawRect(
      Rect.fromLTWH(side, top, s.width - side, bottom - top),
      Paint()..color = const Color(0xff102131),
    );
    if (!compact) labSidebar();
    final left = side + (compact ? 20 : 28);
    final width = s.width - left - (compact ? 20 : 28);
    final paper = m.tab == 2;
    final heading = paper
        ? [
            'Hidden lines',
            'Quantitative invisibility',
            'Contour crossings',
          ][m.paperStep]
        : 'Explore visibility';
    final headingHeight = text(
      heading,
      left,
      102,
      size: compact ? 25 : 30,
      weight: FontWeight.w700,
      width: width,
    );
    final descriptionY = 102 + headingHeight + 10;
    final descriptionHeight = text(
      paper
          ? [
              'A wireframe includes hidden parts of an edge. Compare it with Visible Only to see which parts should be drawn.',
              'QI counts front-facing surface sheets between the eye and a point. Move the probe: QI = 0 means visible.',
              'Contours separate front- and back-facing faces. Measure QI, then add 1 when entering behind a nearer contour; subtract 1 when leaving.',
            ][m.paperStep]
          : 'Move the white probe along edge A–B. Zero means visible.',
      left,
      descriptionY,
      size: compact ? 13 : 14,
      color: muted,
      width: width,
      height: 1.5,
    );
    final y = math.max(
      compact ? 256.0 : 219.0,
      descriptionY + descriptionHeight + (compact ? 54 : 20),
    );
    if (compact) {
      final names = paper
          ? ['HIDDEN LINES', 'QI COUNT', 'CONTOURS']
          : ['EMPTY', '1 SOLID', '2 SOLIDS', 'ORBIT'];
      final widthEach = (width - 6 * (names.length - 1)) / names.length;
      for (var i = 0; i < names.length; i++) {
        button(
          names[i],
          Rect.fromLTWH(left + i * (widthEach + 6), y - 42, widthEach, 32),
          () {
            if (paper) {
              m.selectPaperStep(i);
            } else {
              m.scene = i;
              m.resetCamera();
              m.autoOrbit = i == 3;
              m.refresh();
            }
          },
          selected: paper ? m.paperStep == i : m.scene == i,
          font: 9,
        );
      }
    }
    const modes = ['SHADED', 'WIREFRAME', 'VISIBLE ONLY', 'QI COLORS'];
    final bw = math.min(108.0, (width - 18) / 4);
    for (var i = 0; i < 4; i++) {
      button(
        modes[i],
        Rect.fromLTWH(left + i * (bw + 6), y, bw, 32),
        () {
          m.mode = RenderMode.values[i];
          m.refresh();
        },
        selected: m.mode.index == i,
        font: compact ? 9 : 10,
      );
    }
    final diagramBottom = bottom - 170;
    final diagramTop = y + 48;
    final area = Rect.fromLTWH(
      left,
      diagramTop,
      width,
      math.max(80, diagramBottom - diagramTop),
    );
    final camera = labCamera(area);
    final faces = labScene(m.scene);
    m.stats = renderer.draw(c, area, faces, camera, m.mode);
    final trace = QuantitativeVisibility(
      faces,
      camera.position,
    ).trace(probeStart, probeEnd);
    final spans = trace.spans;
    final a = camera.project(probeStart, area),
        b = camera.project(probeEnd, area);
    if (a != null && b != null) {
      for (final span in spans) {
        if (m.mode == RenderMode.hiddenLine && span.count > 0) continue;
        final start = camera.project(
          probeStart + (probeEnd - probeStart) * span.start,
          area,
        );
        final end = camera.project(
          probeStart + (probeEnd - probeStart) * span.end,
          area,
        );
        if (start != null && end != null) {
          c.drawLine(
            start,
            end,
            Paint()
              ..color = qiColor(span.count)
              ..strokeWidth = 4
              ..strokeCap = StrokeCap.round,
          );
        }
      }
      text('A', a.dx - 22, a.dy - 9, size: 13, color: muted);
      text('B', b.dx + 12, b.dy - 9, size: 13, color: muted);
      final p = camera.project(
        probeStart + (probeEnd - probeStart) * m.probe,
        area,
      );
      if (p != null) {
        c.drawCircle(p, 9, Paint()..color = ink);
        c.drawCircle(p, 5, Paint()..color = white);
        c.drawLine(
          p + const Offset(0, 12),
          p + const Offset(0, 35),
          Paint()..color = muted,
        );
        text('PROBE', p.dx - 20, p.dy + 39, size: 10, color: white, spacing: 1);
      }
    }
    if (m.scene == 0) {
      text(
        'Nothing is in front of this edge.',
        area.center.dx - 110,
        area.center.dy - 65,
        size: 14,
        color: muted,
      );
    }
    label(
      compact ? 'DRAG TO ORBIT' : 'DRAG TO ORBIT  /  SCROLL TO ZOOM',
      left,
      diagramBottom - 8,
    );
    button(
      m.autoOrbit ? 'STOP ORBIT' : 'AUTO ORBIT',
      Rect.fromLTWH(left + width - 115, diagramBottom - 20, 115, 28),
      () {
        m.autoOrbit = !m.autoOrbit;
        m.refresh();
      },
      font: 10,
      selected: m.autoOrbit,
    );
    final inspector = Rect.fromLTWH(left, diagramBottom + 24, width, 126);
    rect(inspector, const Color(0xff112232), border: line);
    final count =
        spans
            .where((e) => m.probe >= e.start - 1e-8 && m.probe <= e.end + 1e-8)
            .firstOrNull
            ?.count ??
        0;
    label('EDGE A–B', left + 18, inspector.top + 15);
    text(
      paper && m.paperStep < 2
          ? 'Drag the white probe to read the count.'
          : 'Start ${trace.seed}  ·  changes ${trace.crossings.isEmpty ? 'none' : trace.crossings.map((e) => e.change > 0 ? '+${e.change}' : '${e.change}').join('  ')}',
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
    final track = Rect.fromLTWH(left + 20, inspector.top + 57, width - 40, 14);
    m.probeRect = track;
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
    c.drawCircle(
      Offset(track.left + track.width * m.probe, track.center.dy),
      10,
      Paint()..color = white,
    );
    c.drawCircle(
      Offset(track.left + track.width * m.probe, track.center.dy),
      4,
      Paint()..color = ink,
    );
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

  Color qiColor(int count) => count == 0
      ? mint
      : count == 1
      ? const Color(0xffff997e)
      : const Color(0xffb29dff);

  void labSidebar() {
    c.drawRect(Rect.fromLTWH(0, 76, 330, s.height - 141), Paint()..color = ink);
    c.drawLine(
      const Offset(329, 76),
      Offset(329, s.height - 65),
      Paint()..color = line,
    );
    label('ARTHUR APPEL · 1967', 28, 108, color: mint);
    text(
      m.tab == 2
          ? 'The Notion of\nQuantitative Invisibility\nand the Machine\nRendering of Solids'
          : 'Which parts of an\nedge are hidden?',
      28,
      143,
      size: m.tab == 2 ? 23 : 27,
      weight: FontWeight.w700,
      width: 274,
      height: 1.3,
    );
    if (m.tab == 2) {
      const titles = [
        'Hidden lines',
        'Quantitative invisibility',
        'Contour crossings',
      ];
      for (var i = 0; i < titles.length; i++) {
        button(
          '${i + 1}   ${titles[i]}',
          Rect.fromLTWH(28, 300 + i * 44, 274, 36),
          () => m.selectPaperStep(i),
          selected: m.paperStep == i,
          font: 12,
        );
      }
      if (s.height > 680) {
        text(
          [
            'Appel studies line drawings of solids with planar faces. Visibility belongs to parts of an edge, not always the whole edge.',
            'Count sheets facing the eye. The back face of a box does not add another count.',
            'A contour separates a front-facing face from a back-facing face. Even a hidden contour can change QI.',
          ][m.paperStep],
          28,
          455,
          size: 14,
          color: muted,
          width: 274,
          height: 1.6,
        );
      }
    } else {
      const names = [
        'Unobstructed edge',
        'One solid',
        'Two overlapping silhouettes',
        'Rotating cube',
      ];
      for (var i = 0; i < names.length; i++) {
        button(
          names[i],
          Rect.fromLTWH(28, 250 + i * 44, 274, 36),
          () {
            m.scene = i;
            m.resetCamera();
            m.autoOrbit = i == 3;
            m.refresh();
          },
          selected: m.scene == i,
          font: 12,
        );
      }
      if (s.height > 680) {
        text(
          'Passing behind a nearer contour can change the count, even when that contour is hidden.',
          28,
          455,
          size: 14,
          color: muted,
          width: 274,
          height: 1.6,
        );
      }
    }
  }

  void footer() {
    final y = s.height - 65;
    c.drawRect(Rect.fromLTWH(0, y, s.width, 65), Paint()..color = ink);
    rule(0, y, s.width);
    if (m.tab == 0) {
      const total = 302.0;
      final x = compact ? (s.width - total) / 2 : s.width - total - 24;
      final top = y + 12;
      button(
        m.followCamera ? 'OVERVIEW' : 'FOLLOW',
        Rect.fromLTWH(x, top, 92, 40),
        () {
          m.followCamera = !m.followCamera;
          m.refresh();
        },
        font: 10,
      );
      button(
        m.paused ? 'RESUME' : 'PAUSE',
        Rect.fromLTWH(x + 100, top, 72, 40),
        () {
          m.paused = !m.paused;
          m.refresh();
        },
        selected: m.paused,
        font: 10,
      );
      button('RESTART', Rect.fromLTWH(x + 180, top, 80, 40), m.reset, font: 10);
      button('?', Rect.fromLTWH(x + 268, top, 34, 40), () {
        m.help = true;
        m.refresh();
      });
      return;
    }
    text('Appel · 1967', 20, y + 25, size: 12, color: muted);
    button(
      'RESET',
      Rect.fromLTWH(s.width - 214, y + 14, 80, 36),
      m.reset,
      font: 10,
    );
    button(
      'READ PAPER',
      Rect.fromLTWH(s.width - 126, y + 14, 110, 36),
      openPaper,
      font: 10,
    );
  }

  void helpOverlay() {
    c.drawRect(Offset.zero & s, Paint()..color = const Color(0xcc07101b));
    final r = Rect.fromCenter(
      center: s.center(Offset.zero),
      width: math.min(490, s.width - 32),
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
      m.tab == 0
          ? 'WASD / arrows · move\nSpace · jump   Shift · run\nDrag · orbit   Scroll · zoom\n\nCollect 8 coins, then reach the star.\n\nV · render mode   C · camera\nP · pause   R · restart'
          : 'Drag · orbit   Scroll · zoom\nMove the white probe to inspect QI.\n\nV · render mode   R · reset\nP · pause   1–3 · switch tabs',
      r.left + 24,
      r.top + 70,
      size: 14,
      color: muted,
      width: r.width - 48,
      height: 1.65,
    );
    button(
      'CLOSE',
      Rect.fromLTWH(r.left + 28, r.bottom - 59, r.width - 56, 35),
      () {
        m.help = false;
        m.refresh();
      },
      selected: true,
    );
  }

  @override
  bool shouldRepaint(DemoPainter oldDelegate) => true;
  @override
  SemanticsBuilderCallback get semanticsBuilder =>
      (Size size) => m.hits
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
