import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'geometry.dart';
import 'world.dart';
import 'demo_selection.dart';
import 'ui/control.dart';

export 'demo_selection.dart';

class DemoModel extends ChangeNotifier {
  DemoModel({Uri? initialUri}) {
    final query = (initialUri ?? Uri.base).queryParameters;
    if (query['tab'] == 'paper') {
      selectTab(DemoTab.paper);
    } else if (query['view'] == 'underside') {
      inspectUnderside();
    }
  }
  final controlsChanged = ChangeNotifier();
  void refresh() {
    controlsChanged.notifyListeners();
    notifyListeners();
  }

  @override
  void dispose() {
    controlsChanged.dispose();
    super.dispose();
  }

  void installControls(List<Hit> controls, Rect probe) {
    hits
      ..clear()
      ..addAll(controls);
    probeRect = probe;
  }

  void clearInput() {
    _keyboardKeys.clear();
    touchKeys.clear();
    pressed = null;
    drag = null;
    dragPointer = null;
    sliding = false;
  }

  void openHelp() {
    clearInput();
    help = true;
    refresh();
  }

  void closeHelp() {
    help = false;
    refresh();
  }

  // Accessible tap controls produce a short movement pulse through the same
  // physics path. Pointer controls continue to support held input.
  void activateMovement(LogicalKeyboardKey key) {
    if (paused || help) return;
    final alreadyHeld = _keyboardKeys.contains(key);
    _keyboardKeys.add(key);
    try {
      tick(1 / 30);
    } finally {
      if (!alreadyHeld) _keyboardKeys.remove(key);
    }
  }

  DemoTab tab = DemoTab.playground;
  LabScene scene = LabScene.overlappingSolids;
  PaperLesson paperStep = PaperLesson.hiddenLines;
  final world = World();
  bool followCamera = false;
  bool auditView = false;
  final touchKeys = <int, LogicalKeyboardKey>{};
  RenderMode mode = RenderMode.hiddenLine;
  // Pointer controls and keyboard cycling share the same order on every tab.
  List<RenderMode> get availableModes => const [
    RenderMode.hiddenLine,
    RenderMode.qi,
    RenderMode.wireframe,
  ];

  void selectMode(RenderMode value) {
    mode = value;
    refresh();
  }

  void cycleRenderMode() {
    final modes = availableModes;
    selectMode(modes[(modes.indexOf(mode) + 1) % modes.length]);
  }

  bool paused = false, help = false, autoOrbit = false;
  double time = 0, fps = 60, yaw = .42, pitch = .62, zoom = 29, probe = .5;
  final _keyboardKeys = <LogicalKeyboardKey>{};
  Set<LogicalKeyboardKey> get keys => {..._keyboardKeys, ...touchKeys.values};
  final hits = <Hit>[];
  Rect probeRect = Rect.zero;
  Offset hover = Offset.zero;
  Offset? drag;
  Hit? pressed;
  int? dragPointer;
  bool sliding = false;
  RenderStats stats = const RenderStats();
  void tick(double elapsedSeconds) {
    if (elapsedSeconds <= 0 || !elapsedSeconds.isFinite || paused || help) {
      return;
    }
    if (tab != DemoTab.playground && !autoOrbit) return;
    // Measure the actual frame interval. Clamping before this calculation
    // hid slow frames by reporting at least 20 fps. Only simulation is capped.
    fps = fps * .95 + (1 / elapsedSeconds) * .05;
    final dt = elapsedSeconds.clamp(0.0, .05);
    time += dt;
    if (autoOrbit) yaw += dt * .22;
    if (tab == DemoTab.playground) _tickPlayground(dt);
    notifyListeners();
  }

  void _tickPlayground(double dt) {
    final held = keys;
    final ix =
        _keyPairStrength(
          held,
          LogicalKeyboardKey.keyD,
          LogicalKeyboardKey.arrowRight,
        ) -
        _keyPairStrength(
          held,
          LogicalKeyboardKey.keyA,
          LogicalKeyboardKey.arrowLeft,
        );
    final iz =
        _keyPairStrength(
          held,
          LogicalKeyboardKey.keyW,
          LogicalKeyboardKey.arrowUp,
        ) -
        _keyPairStrength(
          held,
          LogicalKeyboardKey.keyS,
          LogicalKeyboardKey.arrowDown,
        );
    world.update(
      dt,
      ix * math.cos(yaw) - iz * math.sin(yaw),
      -ix * math.sin(yaw) - iz * math.cos(yaw),
      jump: held.contains(LogicalKeyboardKey.space),
      sprint:
          held.contains(LogicalKeyboardKey.shiftLeft) ||
          held.contains(LogicalKeyboardKey.shiftRight),
    );
  }

  double _keyPairStrength(
    Set<LogicalKeyboardKey> held,
    LogicalKeyboardKey letter,
    LogicalKeyboardKey arrow,
  ) => held.contains(letter) || held.contains(arrow) ? 1.0 : 0;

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

  void selectTab(DemoTab value) {
    clearInput();
    hits.clear();
    probeRect = Rect.zero;
    tab = value;
    mode = tab == DemoTab.playground ? RenderMode.hiddenLine : RenderMode.qi;
    if (tab == DemoTab.paper) _selectPaperScene();
    resetCamera();
    refresh();
  }

  void selectPaperStep(PaperLesson value) {
    paperStep = value;
    _selectPaperScene();
    probe = .5;
    resetCamera();
    refresh();
  }

  void selectLabScene(LabScene value) {
    scene = value;
    probe = value == LabScene.concaveSolid ? .64 : .5;
    resetCamera();
    autoOrbit = value == LabScene.rotatingCube;
    refresh();
  }

  void _selectPaperScene() {
    scene = paperStep == PaperLesson.hiddenLines
        ? LabScene.singleSolid
        : LabScene.overlappingSolids;
    mode = paperStep == PaperLesson.hiddenLines
        ? RenderMode.wireframe
        : RenderMode.qi;
  }

  void resetCamera() {
    auditView = false;
    followCamera = false;
    yaw = tab == DemoTab.playground ? 0.42 : 0;
    pitch = tab == DemoTab.playground ? 0.62 : 0.12;
    if (tab == DemoTab.lab && scene == LabScene.concaveSolid) {
      yaw = -.68;
      pitch = .3;
    }
    zoom = tab == DemoTab.playground ? 29 : 14;
    autoOrbit = false;
  }

  void inspectUnderside() {
    tab = DemoTab.playground;
    mode = RenderMode.hiddenLine;
    pitch = -.35;
    yaw = 0.09599310885968812;
    zoom = 29;
    paused = true;
    followCamera = false;
    auditView = true;
    autoOrbit = false;
    refresh();
  }

  void reset() {
    resetCamera();
    if (tab == DemoTab.playground) world.reset();
    probe = tab == DemoTab.lab && scene == LabScene.concaveSolid ? .64 : .5;
    paused = false;
    refresh();
  }

  void key(KeyEvent event) {
    final k = event.logicalKey;
    if (event is KeyUpEvent) {
      _keyboardKeys.remove(k);
      return;
    }
    if (help) {
      if (k == LogicalKeyboardKey.escape && event is KeyDownEvent) closeHelp();
      return;
    }
    _keyboardKeys.add(k);
    if (event is! KeyDownEvent) return;
    _handleShortcut(k);
  }

  void _handleShortcut(LogicalKeyboardKey key) {
    _selectTabShortcut(key);
    _playbackShortcut(key);
    if (key == LogicalKeyboardKey.keyV) {
      cycleRenderMode();
      return;
    }
    if (key == LogicalKeyboardKey.escape) help = false;
    refresh();
  }

  void _selectTabShortcut(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.digit1) selectTab(DemoTab.playground);
    if (key == LogicalKeyboardKey.digit2) selectTab(DemoTab.lab);
    if (key == LogicalKeyboardKey.digit3) selectTab(DemoTab.paper);
  }

  void _playbackShortcut(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.keyR) reset();
    if (key == LogicalKeyboardKey.keyP) paused = !paused;
    if (key == LogicalKeyboardKey.keyC && tab == DemoTab.playground) {
      followCamera = !followCamera;
    }
  }

  void down(Offset p, int pointer) {
    if (!help && !probeRect.isEmpty && probeRect.inflate(15).contains(p)) {
      sliding = true;
      dragPointer = pointer;
      setProbe(p);
      return;
    }
    for (final hit in hits.reversed) {
      // Input may arrive before the next layout has installed modal controls.
      if (help && hit.label != 'CLOSE') continue;
      if (hit.rect.contains(p)) {
        if (hit.hold != null) {
          touchKeys[pointer] = hit.hold!;

          return;
        }
        pressed = hit;
        dragPointer = pointer;
        return;
      }
    }
    if (help) return;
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
      final stoppedOrbit = autoOrbit;
      autoOrbit = false;
      drag = p;
      if (stoppedOrbit) {
        refresh();
      } else {
        notifyListeners();
      }
    }
  }

  void up(Offset p, int pointer) {
    if (touchKeys.containsKey(pointer)) {
      touchKeys.remove(pointer);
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
    touchKeys.remove(pointer);
    if (pointer == dragPointer) {
      pressed = null;
      drag = null;
      sliding = false;
      dragPointer = null;
    }
  }

  void setProbe(Offset p) {
    probe = ((p.dx - probeRect.left) / probeRect.width).clamp(.001, .999);
    refresh();
  }
}
