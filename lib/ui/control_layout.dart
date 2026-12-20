import 'dart:math' as math;
import 'package:flutter/material.dart'
    show VoidCallback, TextPainter, TextSpan, TextStyle, FontWeight;
import 'package:flutter/services.dart';
import '../demo_model.dart';
import '../geometry.dart';
import '../link.dart';
import 'control.dart';

const lessonTitles = [
  'Hidden lines',
  'Quantitative invisibility',
  'Contour crossings',
];
const lessonDescriptions = [
  'A wireframe includes hidden parts of an edge. Compare it with Visible Only to see which parts should be drawn.',
  'QI counts front-facing surface sheets between the eye and a point. Move the probe: QI = 0 means visible.',
  'Contours separate front- and back-facing faces. Measure QI, then add 1 when entering behind a nearer contour; subtract 1 when leaving.',
];
const renderLabels = {
  RenderMode.hiddenLine: 'VISIBLE ONLY',
  RenderMode.qi: 'QI COLORS',
  RenderMode.wireframe: 'WIREFRAME',
};

/// Shared layout for painting, pointer hit tests, and accessibility.
/// Computing this data never renders a scene or changes application state.
class DemoLayout {
  final List<Hit> controls;
  final Rect probeRect;
  final LessonLayout? lesson;
  DemoLayout._(List<Hit> controls, this.probeRect, this.lesson)
    : controls = List.unmodifiable(controls);

  factory DemoLayout(DemoModel model, Size size) {
    final compact = size.width < 800;
    final tab = model.tab;
    final controls = <Hit>[];
    void button(
      String label,
      Rect rect,
      VoidCallback action, {
      bool selected = false,
      Color? fill,
      double font = 13,
      LogicalKeyboardKey? hold,
    }) {
      controls.add(
        Hit(
          rect,
          () {
            // Accessibility can retain a previous layout's callback until the
            // next frame, after a keyboard shortcut has changed tabs.
            if (model.tab == tab) action();
          },
          label,
          hold: hold,
          selected: selected,
          fill: fill,
          font: font,
        ),
      );
    }

    final modes = model.availableModes;

    void scene(int i) {
      model.scene = LabScene.values[i];
      model.resetCamera();
      model.autoOrbit = i == 3;
      model.refresh();
    }

    final lesson = model.tab == DemoTab.playground
        ? null
        : LessonLayout(model, size);
    if (model.help) {
      final panel = Rect.fromCenter(
        center: size.center(Offset.zero),
        width: math.min(490, size.width - 32),
        height: 360,
      );
      button(
        'CLOSE',
        Rect.fromLTWH(panel.left + 28, panel.bottom - 59, panel.width - 56, 35),
        model.closeHelp,
        selected: true,
      );
      return DemoLayout._(controls, Rect.zero, lesson);
    }
    if (model.tab == DemoTab.playground) {
      final margin = compact ? 16.0 : 24.0, width = compact ? 84.0 : 100.0;
      final columns = compact ? 2 : modes.length;
      final left = size.width - margin - columns * width - (columns - 1) * 6;
      for (var i = 0; i < modes.length; i++) {
        final value = modes[i];
        button(
          renderLabels[value]!,
          Rect.fromLTWH(
            left + (compact ? math.max(0, i - 1) : i) * (width + 6),
            100 + (compact && i > 0 ? 42 : 0),
            compact && i == 0 ? width * 2 + 6 : width,
            36,
          ),
          () => model.selectMode(value),
          selected: model.mode == value,
          font: 10,
        );
      }
      if (compact) {
        final y = size.height - 130;
        for (final entry in [
          ('W', Rect.fromLTWH(64, y - 46, 42, 40), LogicalKeyboardKey.keyW),
          ('A', Rect.fromLTWH(18, y, 42, 40), LogicalKeyboardKey.keyA),
          ('S', Rect.fromLTWH(64, y, 42, 40), LogicalKeyboardKey.keyS),
          ('D', Rect.fromLTWH(110, y, 42, 40), LogicalKeyboardKey.keyD),
          (
            'JUMP',
            Rect.fromLTWH(size.width - 102, y - 13, 78, 54),
            LogicalKeyboardKey.space,
          ),
        ]) {
          button(
            entry.$1,
            entry.$2,
            () => model.activateMovement(entry.$3),
            hold: entry.$3,
            selected: entry.$3 == LogicalKeyboardKey.space,
          );
        }
      }
    } else {
      final l = lesson!;
      final paper = model.tab == DemoTab.paper;
      if (compact) {
        final names = paper
            ? ['HIDDEN LINES', 'QI COUNT', 'CONTOURS']
            : ['EMPTY', '1 SOLID', '2 SOLIDS', 'ORBIT'];
        final width = (l.width - 6 * (names.length - 1)) / names.length;
        for (var i = 0; i < names.length; i++) {
          button(
            names[i],
            Rect.fromLTWH(l.left + i * (width + 6), l.modesY - 42, width, 32),
            () =>
                paper ? model.selectPaperStep(PaperLesson.values[i]) : scene(i),
            selected: paper
                ? model.paperStep.index == i
                : model.scene.index == i,
            font: 9,
          );
        }
      } else {
        final names = paper
            ? lessonTitles
            : [
                'Unobstructed edge',
                'One solid',
                'Two overlapping silhouettes',
                'Rotating cube',
              ];
        for (var i = 0; i < names.length; i++) {
          button(
            paper ? '${i + 1}   ${names[i]}' : names[i],
            Rect.fromLTWH(28, (paper ? 300 : 250) + i * 44, 274, 36),
            () =>
                paper ? model.selectPaperStep(PaperLesson.values[i]) : scene(i),
            selected: paper
                ? model.paperStep.index == i
                : model.scene.index == i,
            font: 12,
          );
        }
      }
      final width = math.min(
        108.0,
        (l.width - 6 * (modes.length - 1)) / modes.length,
      );
      for (var i = 0; i < modes.length; i++) {
        final value = modes[i];
        button(
          renderLabels[value]!,
          Rect.fromLTWH(l.left + i * (width + 6), l.modesY, width, 32),
          () => model.selectMode(value),
          selected: model.mode == value,
          font: compact ? 9 : 10,
        );
      }
      button(
        model.autoOrbit ? 'STOP ORBIT' : 'AUTO ORBIT',
        Rect.fromLTWH(l.left + l.width - 115, l.diagramBottom - 20, 115, 28),
        () {
          model.autoOrbit = !model.autoOrbit;
          model.refresh();
        },
        font: 10,
        selected: model.autoOrbit,
      );
    }
    final start = compact ? 154.0 : math.max(260.0, size.width / 2 - 180);
    final tabWidth = compact
        ? math.min(96.0, (size.width - 170) / 3 - 6)
        : 128.0;
    for (var i = 0; i < 3; i++) {
      final x = start + i * (tabWidth + 6);
      if (x + tabWidth > size.width - 10) break;
      button(
        (compact
            ? ['PLAY', 'LAB', 'PAPER']
            : ['PLAYGROUND', 'VISIBILITY LAB', 'THE PAPER'])[i],
        Rect.fromLTWH(x, 21, tabWidth, 34),
        () => model.selectTab(DemoTab.values[i]),
        selected: model.tab.index == i,
        fill: model.tab.index == i
            ? const Color(0xff88efd0)
            : const Color(0xff101d2c),
        font: compact ? 11 : 12,
      );
    }
    final footerY = size.height - 65;
    if (model.tab == DemoTab.playground) {
      final x = compact ? (size.width - 302) / 2 : size.width - 326;
      button(
        model.followCamera ? 'OVERVIEW' : 'FOLLOW',
        Rect.fromLTWH(x, footerY + 12, 92, 40),
        () {
          model.followCamera = !model.followCamera;
          model.refresh();
        },
        font: 10,
      );
      button(
        model.paused ? 'RESUME' : 'PAUSE',
        Rect.fromLTWH(x + 100, footerY + 12, 72, 40),
        () {
          model.paused = !model.paused;
          model.refresh();
        },
        font: 10,
        selected: model.paused,
      );
      button(
        'RESTART',
        Rect.fromLTWH(x + 180, footerY + 12, 80, 40),
        model.reset,
        font: 10,
      );
      button('?', Rect.fromLTWH(x + 268, footerY + 12, 34, 40), model.openHelp);
    } else {
      button(
        'RESET',
        Rect.fromLTWH(size.width - 214, footerY + 14, 80, 36),
        model.reset,
        font: 10,
      );
      button(
        'READ PAPER',
        Rect.fromLTWH(size.width - 126, footerY + 14, 110, 36),
        openPaper,
        font: 10,
      );
    }
    return DemoLayout._(controls, lesson?.probeRect ?? Rect.zero, lesson);
  }
}

class LessonLayout {
  final double left, width, descriptionY, modesY, diagramBottom;
  final String heading, description;
  LessonLayout._(
    this.left,
    this.width,
    this.heading,
    this.description,
    this.descriptionY,
    this.modesY,
    this.diagramBottom,
  );
  factory LessonLayout(DemoModel model, Size size) {
    final compact = size.width < 800, paper = model.tab == DemoTab.paper;
    final left = compact ? 20.0 : 358.0,
        width = size.width - left - (compact ? 20 : 28);
    final heading = paper
        ? lessonTitles[model.paperStep.index]
        : 'Explore visibility';
    final description = paper
        ? lessonDescriptions[model.paperStep.index]
        : 'Move the white probe along edge A–B. Zero means visible.';
    double height(
      String value,
      double font,
      double lineHeight,
      FontWeight weight,
    ) {
      final painter = TextPainter(
        text: TextSpan(
          text: value,
          style: TextStyle(
            fontFamily: 'Roboto',
            fontSize: font,
            height: lineHeight,
            fontWeight: weight,
            letterSpacing: 0,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 10,
      )..layout(maxWidth: math.max(1, width));
      final result = painter.height;
      painter.dispose();
      return result;
    }

    final descriptionY =
        112 + height(heading, compact ? 25 : 30, 1.35, FontWeight.w700);
    final y = math.max(
      compact ? 256.0 : 219.0,
      descriptionY +
          height(description, compact ? 13 : 14, 1.5, FontWeight.w400) +
          (compact ? 54 : 20),
    );
    return LessonLayout._(
      left,
      width,
      heading,
      description,
      descriptionY,
      y,
      size.height - 235,
    );
  }
  Rect get diagram => Rect.fromLTWH(
    left,
    modesY + 48,
    width,
    math.max(80, diagramBottom - modesY - 48),
  );
  Rect get inspector => Rect.fromLTWH(left, diagramBottom + 24, width, 126);
  Rect get probeRect =>
      Rect.fromLTWH(left + 20, inspector.top + 57, width - 40, 14);
}
