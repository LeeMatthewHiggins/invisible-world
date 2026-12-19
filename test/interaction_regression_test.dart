import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:invisible_world/main.dart';
import 'package:invisible_world/ui/control_layout.dart';
import 'package:invisible_world/geometry.dart';
import 'package:invisible_world/renderer.dart';

void paint(DemoModel model) {
  final layout = DemoLayout(model, const ui.Size(390, 844));
  model.installControls(layout.controls, layout.probeRect);
  final recorder = ui.PictureRecorder();
  DemoPainter(model).paint(ui.Canvas(recorder), const ui.Size(390, 844));
  recorder.endRecording().dispose();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('releasing one input preserves another held input', () {
    final m = DemoModel();
    addTearDown(m.dispose);
    paint(m);
    m.key(
      const KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.keyW,
        logicalKey: LogicalKeyboardKey.keyW,
        timeStamp: Duration.zero,
      ),
    );
    final point = m.hits.singleWhere((h) => h.label == 'W').rect.center;
    m.down(point, 1);
    m.up(point, 1);
    expect(
      m.keys.contains(LogicalKeyboardKey.keyW),
      isTrue,
      reason: 'Physical W is still held',
    );
  });
  test(
    'touch holders survive keyboard release and independent cancellation',
    () {
      final model = DemoModel();
      addTearDown(model.dispose);
      paint(model);
      final forward = model.hits.singleWhere((h) => h.label == 'W').rect.center;
      model.down(forward, 1);
      model.down(forward, 2);
      model.key(
        const KeyDownEvent(
          physicalKey: PhysicalKeyboardKey.keyW,
          logicalKey: LogicalKeyboardKey.keyW,
          timeStamp: Duration.zero,
        ),
      );
      model.key(
        const KeyUpEvent(
          physicalKey: PhysicalKeyboardKey.keyW,
          logicalKey: LogicalKeyboardKey.keyW,
          timeStamp: Duration.zero,
        ),
      );
      expect(model.keys, contains(LogicalKeyboardKey.keyW));
      model.cancel(1);
      expect(model.keys, contains(LogicalKeyboardKey.keyW));
      model.up(forward, 2);
      expect(model.keys, isEmpty);
    },
  );
  test('help blocks movement, orbiting and background keyboard shortcuts', () {
    final model = DemoModel();
    addTearDown(model.dispose);
    paint(model);
    model.openHelp();
    paint(model);
    expect(model.hits.map((h) => h.label), ['CLOSE']);
    final yaw = model.yaw, time = model.time;
    model.down(const Offset(20, 300), 1);
    model.move(const Offset(90, 360), 1);
    model.key(
      const KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.keyV,
        logicalKey: LogicalKeyboardKey.keyV,
        timeStamp: Duration.zero,
      ),
    );
    model.tick(1 / 60);
    expect(model.yaw, yaw);
    expect(model.time, time);
    expect(model.mode, RenderMode.shaded);
    model.key(
      const KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.escape,
        logicalKey: LogicalKeyboardKey.escape,
        timeStamp: Duration.zero,
      ),
    );
    expect(model.help, isFalse);
  });
  test('paper is idle until orbit is enabled and stops again on pause', () {
    final model = DemoModel()..selectTab(DemoTab.paper);
    addTearDown(model.dispose);
    var repaints = 0;
    model.addListener(() => repaints++);
    model.tick(1 / 60);
    expect(repaints, 0);
    model.autoOrbit = true;
    final yaw = model.yaw;
    model.tick(1 / 60);
    expect(repaints, 1);
    expect(model.yaw, greaterThan(yaw));
    model.paused = true;
    model.tick(1 / 60);
    expect(repaints, 1);
  });
  test('help overlay blocks underlying controls', () {
    final m = DemoModel();
    addTearDown(m.dispose);
    paint(m);
    final point = m.hits
        .singleWhere((h) => h.label == 'VISIBLE ONLY')
        .rect
        .center;
    m.openHelp();
    // No layout frame yet: stale hit targets must also be blocked.
    m.down(point, 1);
    m.up(point, 1);
    expect(
      m.mode,
      RenderMode.shaded,
      reason: 'Help is covering the mode controls',
    );
  });
  test('static lab ticks do not invalidate identical content', () {
    final m = DemoModel()..selectTab(DemoTab.lab);
    addTearDown(m.dispose);
    var repaints = 0;
    m.addListener(() => repaints++);
    for (var i = 0; i < 60; i++) {
      m.tick(1 / 60);
    }
    expect(repaints, 0, reason: 'No orbit, animation or user input');
  });
  testWidgets('semantics follows a tab change', (tester) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(const InvisibleWorld());
      await tester.pump();
      final cp = tester.widget<CustomPaint>(find.byType(CustomPaint));
      final model = (cp.painter! as DemoPainter).model;
      List<String> labels() {
        final result = <String>[];
        void walk(SemanticsNode node) {
          result.add(node.getSemanticsData().label);
          node.visitChildren((child) {
            walk(child);
            return true;
          });
        }

        walk(tester.getSemantics(find.byType(CustomPaint)));
        return result;
      }

      expect(labels(), contains('FOLLOW'));
      model.selectTab(DemoTab.lab);
      await tester.pump();
      expect(labels(), contains('READ PAPER'));
      expect(labels(), isNot(contains('FOLLOW')));
      model.autoOrbit = true;
      model.refresh();
      await tester.pump();
      expect(labels(), contains('STOP ORBIT'));
      model.down(const Offset(350, 440), 1);
      model.move(const Offset(360, 440), 1);
      model.up(const Offset(360, 440), 1);
      await tester.pump();
      expect(labels(), contains('AUTO ORBIT'));
      expect(labels(), isNot(contains('STOP ORBIT')));
      model.selectTab(DemoTab.playground);
      await tester.pump();
      model.paused = true;
      model.refresh();
      await tester.pump();
      expect(labels(), contains('RESUME'));
      expect(labels(), isNot(contains('PAUSE')));
      model.openHelp();
      await tester.pump();
      expect(labels().where((label) => label.isNotEmpty).toList(), ['CLOSE']);
      model.closeHelp();
      await tester.pump();
      expect(labels(), contains('FOLLOW'));
      await tester.pumpWidget(const SizedBox());
    } finally {
      handle.dispose();
    }
  });
  testWidgets('focus loss clears movement', (tester) async {
    await tester.pumpWidget(const InvisibleWorld());
    await tester.pump();
    final model =
        (tester.widget<CustomPaint>(find.byType(CustomPaint)).painter!
                as DemoPainter)
            .model;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyW);
    expect(model.keys.contains(LogicalKeyboardKey.keyW), isTrue);
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    expect(model.keys.contains(LogicalKeyboardKey.keyW), isFalse);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyW);
    await tester.pumpWidget(const SizedBox());
  });
  test('shaded renderer preserves a face hole', () async {
    final face = Face3(
      const [V3(-2, -2, 0), V3(2, -2, 0), V3(2, 2, 0), V3(-2, 2, 0)],
      const Color(0xffffffff),
      holes: const [
        [V3(-.5, -.5, 0), V3(-.5, .5, 0), V3(.5, .5, 0), V3(.5, -.5, 0)],
      ],
    );
    final recorder = ui.PictureRecorder();
    CanvasRenderer().draw(
      ui.Canvas(recorder),
      const Rect.fromLTWH(0, 0, 100, 100),
      [face],
      const Camera3(V3(0, 0, 10), V3(0, 0, 0), focal: 100),
      RenderMode.shaded,
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(100, 100);
    final pixels = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final alpha = pixels!.getUint8((50 * 100 + 50) * 4 + 3);
    final solidAlpha = pixels.getUint8((50 * 100 + 60) * 4 + 3);
    image.dispose();
    picture.dispose();
    expect(
      alpha,
      0,
      reason: 'The centre lies in the hole and should stay transparent',
    );
    expect(
      solidAlpha,
      255,
      reason: 'The surrounding face must still be filled',
    );
  });
}
