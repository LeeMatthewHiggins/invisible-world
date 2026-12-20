import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:invisible_world/geometry.dart';
import 'package:invisible_world/main.dart';
import 'package:invisible_world/ui/control_layout.dart';

final physicalKeys = {
  LogicalKeyboardKey.keyW: PhysicalKeyboardKey.keyW,
  LogicalKeyboardKey.keyD: PhysicalKeyboardKey.keyD,
  LogicalKeyboardKey.keyP: PhysicalKeyboardKey.keyP,
  LogicalKeyboardKey.keyR: PhysicalKeyboardKey.keyR,
  LogicalKeyboardKey.keyV: PhysicalKeyboardKey.keyV,
  LogicalKeyboardKey.digit1: PhysicalKeyboardKey.digit1,
  LogicalKeyboardKey.digit2: PhysicalKeyboardKey.digit2,
  LogicalKeyboardKey.digit3: PhysicalKeyboardKey.digit3,
  LogicalKeyboardKey.escape: PhysicalKeyboardKey.escape,
};

void keyDown(DemoModel model, LogicalKeyboardKey key) {
  model.key(
    KeyDownEvent(
      physicalKey: physicalKeys[key]!,
      logicalKey: key,
      timeStamp: Duration.zero,
    ),
  );
}

void keyUp(DemoModel model, LogicalKeyboardKey key) {
  model.key(
    KeyUpEvent(
      physicalKey: physicalKeys[key]!,
      logicalKey: key,
      timeStamp: const Duration(milliseconds: 1),
    ),
  );
}

void tapKey(DemoModel model, LogicalKeyboardKey key) {
  keyDown(model, key);
  keyUp(model, key);
}

void advance(DemoModel model, [int frames = 60]) {
  for (var i = 0; i < frames; i++) {
    model.tick(1 / 120);
  }
}

void collectFirstCoin(DemoModel model) {
  model.yaw = 0;
  keyDown(model, LogicalKeyboardKey.keyW);
  advance(model);
  keyUp(model, LogicalKeyboardKey.keyW);
  expect(model.world.collectedCoins, 1);
}

void paintControls(DemoModel model, [Size size = const Size(390, 844)]) {
  final layout = DemoLayout(model, size);
  model.installControls(layout.controls, layout.probeRect);
  final recorder = ui.PictureRecorder();
  DemoPainter(model).paint(Canvas(recorder), size);
  recorder.endRecording().dispose();
}

void tapControl(DemoModel model, String label, Size size) {
  final point = model.hits.singleWhere((hit) => hit.label == label).rect.center;
  model.down(point, 1);
  model.up(point, 1);
  paintControls(model, size);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'keyboard movement is camera relative and stops when the key is released',
    () {
      final model = DemoModel();
      addTearDown(model.dispose);
      final start = model.world.player;
      keyDown(model, LogicalKeyboardKey.keyW);
      advance(model);
      expect(model.world.player.z, lessThan(start.z - 1));
      expect(model.world.player.x, lessThan(start.x));
      keyUp(model, LogicalKeyboardKey.keyW);
      final stopped = model.world.player;
      advance(model);
      expect(model.world.player.x, stopped.x);
      expect(model.world.player.z, stopped.z);
    },
  );

  test('pause freezes the world and presentation clock until resumed', () {
    final model = DemoModel();
    addTearDown(model.dispose);
    keyDown(model, LogicalKeyboardKey.keyD);
    advance(model, 12);
    tapKey(model, LogicalKeyboardKey.keyP);
    final position = model.world.player;
    final clock = model.time, worldClock = model.world.time;
    advance(model, 240);
    expect(model.time, clock);
    expect(model.world.time, worldClock);
    expect(model.world.player.x, position.x);
    expect(model.world.player.z, position.z);
    tapKey(model, LogicalKeyboardKey.keyP);
    advance(model, 24);
    expect(model.time, greaterThan(clock));
    expect(model.world.player.x, greaterThan(position.x));
  });

  test('restart returns to spawn and restores collectibles and camera', () {
    final model = DemoModel();
    addTearDown(model.dispose);
    collectFirstCoin(model);
    model.zoom = 10;
    model.followCamera = true;
    tapKey(model, LogicalKeyboardKey.keyP);
    tapKey(model, LogicalKeyboardKey.keyR);
    expect(model.world.collectedCoins, 0);
    expect(model.world.player.x, 0);
    expect(model.world.player.y, 0);
    expect(model.world.player.z, 5);
    expect(model.paused, isFalse);
    expect(model.followCamera, isFalse);
    expect(model.zoom, 29);
  });

  test('visiting the lab and paper preserves game progress and position', () {
    final model = DemoModel();
    addTearDown(model.dispose);
    collectFirstCoin(model);
    final position = model.world.player;
    final worldClock = model.world.time;
    tapKey(model, LogicalKeyboardKey.digit2);
    advance(model);
    expect(model.tab, DemoTab.lab);
    tapKey(model, LogicalKeyboardKey.digit3);
    advance(model);
    expect(model.tab, DemoTab.paper);
    tapKey(model, LogicalKeyboardKey.digit1);
    expect(model.tab, DemoTab.playground);
    expect(model.mode, RenderMode.hiddenLine);
    expect(model.world.collectedCoins, 1);
    expect(model.world.player.x, position.x);
    expect(model.world.player.z, position.z);
    expect(model.world.time, worldClock);
  });

  test('V cycles the same line modes on every tab', () {
    final model = DemoModel();
    addTearDown(model.dispose);
    expect(model.mode, RenderMode.hiddenLine);
    for (final tab in DemoTab.values) {
      model.selectTab(tab);
      model.selectMode(RenderMode.hiddenLine);
      for (var cycle = 0; cycle < 2; cycle++) {
        for (final expected in [
          RenderMode.qi,
          RenderMode.wireframe,
          RenderMode.hiddenLine,
        ]) {
          tapKey(model, LogicalKeyboardKey.keyV);
          expect(model.mode, expected);
        }
      }
    }
  });

  test('independent touch movement and jump release on up or cancellation', () {
    final model = DemoModel();
    addTearDown(model.dispose);
    paintControls(model);
    final forward = model.hits.singleWhere((h) => h.label == 'W').rect.center;
    final jump = model.hits.singleWhere((h) => h.label == 'JUMP').rect.center;
    model.down(forward, 1);
    model.down(jump, 2);
    advance(model, 12);
    expect(model.world.player.z, lessThan(5));
    expect(model.world.player.y, greaterThan(0));
    model.up(const Offset(380, 100), 1); // Release outside the button.
    expect(model.keys, isNot(contains(LogicalKeyboardKey.keyW)));
    expect(model.keys, contains(LogicalKeyboardKey.space));
    model.cancel(2);
    expect(model.keys, isNot(contains(LogicalKeyboardKey.space)));
    expect(model.touchKeys, isEmpty);
    final stopped = model.world.player;
    advance(model);
    expect(model.world.player.x, stopped.x);
    expect(model.world.player.z, stopped.z);
  });

  for (final size in [
    const Size(320, 740),
    const Size(390, 844),
    const Size(810, 700),
    const Size(1440, 900),
  ]) {
    test('playground controls fit and remain independently tappable at '
        '${size.width.toInt()}x${size.height.toInt()}', () {
      final model = DemoModel();
      addTearDown(model.dispose);
      paintControls(model, size);
      expect(model.stats.visible, greaterThan(0));
      expect(model.stats.hidden, greaterThan(0));
      final labels = [
        'WIREFRAME',
        'VISIBLE ONLY',
        'QI COLORS',
        'FOLLOW',
        'PAUSE',
        'RESTART',
        '?',
        if (size.width < 800) ...[
          'PLAY',
          'LAB',
          'PAPER',
          'W',
          'A',
          'S',
          'D',
          'JUMP',
        ] else ...[
          'PLAYGROUND',
          'VISIBILITY LAB',
          'THE PAPER',
        ],
      ];
      final controls = labels
          .map((label) => model.hits.singleWhere((hit) => hit.label == label))
          .toList();
      for (var i = 0; i < controls.length; i++) {
        final control = controls[i];
        final rect = control.rect;
        expect(rect.left, greaterThanOrEqualTo(0), reason: control.label);
        expect(rect.top, greaterThanOrEqualTo(0), reason: control.label);
        expect(
          rect.right,
          lessThanOrEqualTo(size.width),
          reason: control.label,
        );
        expect(
          rect.bottom,
          lessThanOrEqualTo(size.height),
          reason: control.label,
        );
        expect(rect.isEmpty, isFalse, reason: control.label);
        for (final other in controls.skip(i + 1)) {
          expect(
            rect.overlaps(other.rect),
            isFalse,
            reason: '${control.label} overlaps ${other.label}',
          );
        }
      }
    });

    test('playground controls switch views without losing progress at '
        '${size.width.toInt()}x${size.height.toInt()}', () {
      final model = DemoModel();
      addTearDown(model.dispose);
      collectFirstCoin(model);
      final position = model.world.player;
      final worldClock = model.world.time;
      paintControls(model, size);
      final modes = {
        'WIREFRAME': RenderMode.wireframe,
        'VISIBLE ONLY': RenderMode.hiddenLine,
        'QI COLORS': RenderMode.qi,
      };
      for (final mode in modes.entries) {
        tapControl(model, mode.key, size);
        expect(model.mode, mode.value);
        expect(
          model.hits.singleWhere((hit) => hit.label == mode.key).selected,
          isTrue,
        );
        expect(model.world.collectedCoins, 1);
        expect(model.world.player.x, position.x);
        expect(model.world.player.y, position.y);
        expect(model.world.player.z, position.z);
        expect(model.world.time, worldClock);
      }

      tapControl(model, 'FOLLOW', size);
      expect(model.followCamera, isTrue);
      tapControl(model, 'OVERVIEW', size);
      expect(model.followCamera, isFalse);

      tapControl(model, 'PAUSE', size);
      expect(model.paused, isTrue);
      advance(model);
      expect(model.world.time, worldClock);
      tapControl(model, 'RESUME', size);
      expect(model.paused, isFalse);
      advance(model);
      expect(model.world.time, greaterThan(worldClock));

      tapControl(model, '?', size);
      expect(model.help, isTrue);
      tapKey(model, LogicalKeyboardKey.escape);
      expect(model.help, isFalse);
      paintControls(model, size);
      tapControl(model, 'FOLLOW', size);
      tapControl(model, 'PAUSE', size);
      tapControl(model, 'RESTART', size);
      expect(model.world.collectedCoins, 0);
      expect(model.world.player.x, 0);
      expect(model.world.player.y, 0);
      expect(model.world.player.z, 5);
      expect(model.paused, isFalse);
      expect(model.followCamera, isFalse);
    });
  }

  for (final size in [const Size(1440, 900), const Size(390, 844)]) {
    testWidgets(
      'all tabs paint and respond at ${size.width.toInt()}x${size.height.toInt()}',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        await tester.pumpWidget(const InvisibleWorld());
        await tester.pump(const Duration(milliseconds: 16));
        final painter =
            tester.widget<CustomPaint>(find.byType(CustomPaint)).painter!
                as DemoPainter;
        final model = painter.model;
        for (final tab in [0, 1, 2]) {
          final label = size.width < 800
              ? ['PLAY', 'LAB', 'PAPER'][tab]
              : ['PLAYGROUND', 'VISIBILITY LAB', 'THE PAPER'][tab];
          final button = model.hits.singleWhere((hit) => hit.label == label);
          await tester.tapAt(button.rect.center);
          await tester.pump(const Duration(milliseconds: 16));
          expect(model.tab, DemoTab.values[tab]);
          expect(model.stats.faces, greaterThan(0));
          expect(tester.takeException(), isNull);
        }
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
