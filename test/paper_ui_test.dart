import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:invisible_world/geometry.dart';
import 'package:invisible_world/main.dart';
import 'package:invisible_world/ui/control_layout.dart';

void paintPaper(DemoModel model, ui.Size size) {
  final layout = DemoLayout(model, size);
  model.installControls(layout.controls, layout.probeRect);
  final recorder = ui.PictureRecorder();
  DemoPainter(model).paint(ui.Canvas(recorder), size);
  recorder.endRecording().dispose();
}

void tapPaperControl(DemoModel model, String label, ui.Size size) {
  final point = model.hits.singleWhere((hit) => hit.label == label).rect.center;
  model.down(point, 1);
  model.up(point, 1);
  paintPaper(model, size);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('paper deep link opens the first lesson at its comparison view', () {
    final model = DemoModel(
      initialUri: Uri.parse('https://example.test/?tab=paper'),
    );
    addTearDown(model.dispose);
    expect(model.tab, DemoTab.paper);
    expect(model.paperStep, PaperLesson.hiddenLines);
    expect(model.scene, LabScene.singleSolid);
    expect(model.mode, RenderMode.wireframe);
    expect(model.zoom, 14);
    expect(model.autoOrbit, isFalse);
  });

  test(
    'paper deep link takes precedence over the camera regression fixture',
    () {
      final model = DemoModel(
        initialUri: Uri.parse('https://example.test/?tab=paper&view=underside'),
      );
      addTearDown(model.dispose);
      expect(model.tab, DemoTab.paper);
      expect(model.auditView, isFalse);
      expect(model.paused, isFalse);
      expect(model.mode, RenderMode.wireframe);
    },
  );

  test(
    'ordinary URLs and the existing underside fixture retain their views',
    () {
      final ordinary = DemoModel(
        initialUri: Uri.parse('https://example.test/'),
      );
      final unknown = DemoModel(
        initialUri: Uri.parse('https://example.test/?tab=unknown'),
      );
      final underside = DemoModel(
        initialUri: Uri.parse('https://example.test/?view=underside'),
      );
      for (final model in [ordinary, unknown, underside]) {
        addTearDown(model.dispose);
        expect(model.tab, DemoTab.playground);
      }
      expect(ordinary.mode, RenderMode.hiddenLine);
      expect(unknown.mode, RenderMode.hiddenLine);
      expect(underside.mode, RenderMode.hiddenLine);
      expect(underside.auditView, isTrue);
      expect(underside.paused, isTrue);
    },
  );

  test(
    'each lesson restores a comparable view without resetting game progress',
    () {
      final model = DemoModel();
      addTearDown(model.dispose);
      model.world.coins.first.collected = true;
      model.world.player = const V3(1, 0, 3);
      model.selectTab(DemoTab.paper);
      final worldTime = model.world.time;

      for (final step in [2, 1, 0]) {
        model.yaw = 1.7;
        model.pitch = -.3;
        model.zoom = 33;
        model.probe = .9;
        model.autoOrbit = true;
        model.selectPaperStep(PaperLesson.values[step]);

        expect(model.tab, DemoTab.paper);
        expect(model.paperStep, PaperLesson.values[step]);
        expect(
          model.scene,
          step == 0 ? LabScene.singleSolid : LabScene.overlappingSolids,
        );
        expect(model.mode, step == 0 ? RenderMode.wireframe : RenderMode.qi);
        expect(model.yaw, 0);
        expect(model.pitch, .12);
        expect(model.zoom, 14);
        expect(model.probe, .5);
        expect(model.autoOrbit, isFalse);
        expect(model.world.collectedCoins, 1);
        expect(model.world.player.x, 1);
        expect(model.world.player.y, 0);
        expect(model.world.player.z, 3);
        expect(model.world.time, worldTime);
      }

      model.selectTab(DemoTab.playground);
      expect(model.tab, DemoTab.playground);
      expect(model.mode, RenderMode.hiddenLine);
      expect(model.world.collectedCoins, 1);
      model.selectTab(DemoTab.lab);
      expect(model.tab, DemoTab.lab);
      expect(model.mode, RenderMode.qi);
    },
  );

  for (final size in [
    const ui.Size(390, 844),
    const ui.Size(951, 610),
    const ui.Size(1440, 900),
  ]) {
    test('concave lab and its probe remain usable at '
        '${size.width.toInt()}x${size.height.toInt()}', () {
      final model = DemoModel();
      addTearDown(model.dispose);
      model.selectTab(DemoTab.lab);
      paintPaper(model, size);
      final label = size.width < 800 ? 'L-SOLID' : 'Concave L-solid';
      tapPaperControl(model, label, size);

      expect(model.scene, LabScene.concaveSolid);
      expect(model.mode, RenderMode.qi);
      expect(model.yaw, -.68);
      expect(model.pitch, .3);
      expect(model.probe, .64);
      expect(model.autoOrbit, isFalse);
      expect(
        model.hits.singleWhere((hit) => hit.label == label).selected,
        isTrue,
      );
      final viewport = ui.Offset.zero & size;
      for (var i = 0; i < model.hits.length; i++) {
        final control = model.hits[i];
        expect(
          viewport.intersect(control.rect),
          control.rect,
          reason: '${control.label} outside viewport',
        );
        for (final other in model.hits.skip(i + 1)) {
          expect(
            control.rect.overlaps(other.rect),
            isFalse,
            reason: '${control.label} overlaps ${other.label}',
          );
        }
      }
      expect(viewport.intersect(model.probeRect), model.probeRect);
      final point = ui.Offset(
        model.probeRect.left + model.probeRect.width * .4,
        model.probeRect.center.dy,
      );
      model.down(point, 3);
      model.up(point, 3);
      expect(model.probe, closeTo(.4, 1e-12));
      tapPaperControl(model, 'RESET', size);
      expect(model.scene, LabScene.concaveSolid);
      expect(model.probe, .64);
      expect(model.yaw, -.68);
      expect(model.pitch, .3);
    });

    test('lab and paper line modes remain selectable at '
        '${size.width.toInt()}x${size.height.toInt()}', () {
      final model = DemoModel();
      addTearDown(model.dispose);
      for (final tab in [DemoTab.lab, DemoTab.paper]) {
        model.selectTab(tab);
        paintPaper(model, size);
        for (final choice in {
          'QI COLORS': RenderMode.qi,
          'WIREFRAME': RenderMode.wireframe,
          'VISIBLE ONLY': RenderMode.hiddenLine,
        }.entries) {
          tapPaperControl(model, choice.key, size);
          expect(model.mode, choice.value);
          expect(
            model.hits.singleWhere((hit) => hit.label == choice.key).selected,
            isTrue,
          );
        }
        model.selectTab(DemoTab.playground);
        expect(model.mode, RenderMode.hiddenLine);
      }
    });

    test('paper lessons and original source remain reachable at '
        '${size.width.toInt()}x${size.height.toInt()}', () {
      final model = DemoModel(
        initialUri: Uri.parse('https://example.test/?tab=paper'),
      );
      addTearDown(model.dispose);
      final lessonLabels = size.width < 800
          ? ['HIDDEN LINES', 'QI COUNT', 'CONTOURS']
          : [
              '1   Hidden lines',
              '2   Quantitative invisibility',
              '3   Contour crossings',
            ];
      paintPaper(model, size);

      for (var step = 0; step < lessonLabels.length; step++) {
        tapPaperControl(model, lessonLabels[step], size);
        expect(model.paperStep, PaperLesson.values[step]);
        expect(
          model.scene,
          step == 0 ? LabScene.singleSolid : LabScene.overlappingSolids,
        );
        expect(model.mode, step == 0 ? RenderMode.wireframe : RenderMode.qi);

        final controls = [...lessonLabels, 'READ PAPER']
            .map((label) => model.hits.singleWhere((hit) => hit.label == label))
            .toList();
        for (var i = 0; i < controls.length; i++) {
          final control = controls[i];
          expect(
            control.rect.left,
            greaterThanOrEqualTo(0),
            reason: control.label,
          );
          expect(
            control.rect.top,
            greaterThanOrEqualTo(0),
            reason: control.label,
          );
          expect(
            control.rect.right,
            lessThanOrEqualTo(size.width),
            reason: control.label,
          );
          expect(
            control.rect.bottom,
            lessThanOrEqualTo(size.height),
            reason: control.label,
          );
          expect(control.rect.isEmpty, isFalse, reason: control.label);
          for (final other in controls.skip(i + 1)) {
            expect(
              control.rect.overlaps(other.rect),
              isFalse,
              reason: '${control.label} overlaps ${other.label}',
            );
          }
        }
        expect(model.probeRect.isEmpty, isFalse);
        expect(model.probeRect.left, greaterThanOrEqualTo(0));
        expect(model.probeRect.right, lessThanOrEqualTo(size.width));
        expect(model.probeRect.bottom, lessThanOrEqualTo(size.height));
      }
    });
  }
}
