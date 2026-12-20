// Deterministic capture of the real app painter, not a browser FPS recording.
// Run explicitly; this tool is outside the normal test/ suite:
// flutter test tool/capture_demo_test.dart --reporter expanded
// ffmpeg -framerate 30 -i artifacts/demo-video/frames/frame_%04d.png \
//   -c:v libx264 -preset slow -crf 18 -pix_fmt yuv420p -movflags +faststart \
//   -an artifacts/demo-video/invisible-world-10s.mp4
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:invisible_world/geometry.dart';
import 'package:invisible_world/main.dart';

const _portrait = bool.fromEnvironment('DEMO_CAPTURE_PORTRAIT');
const _width = _portrait ? 1080 : 1280;
const _height = _portrait ? 1920 : 720;
const _logicalWidth = _portrait ? 450.0 : 1280.0;
const _logicalHeight = _portrait ? 800.0 : 720.0;
const _fps = 30;
const _frameCount = int.fromEnvironment(
  'DEMO_CAPTURE_FRAMES',
  defaultValue: 300,
);
const _output = String.fromEnvironment(
  'DEMO_CAPTURE_PATH',
  defaultValue: 'artifacts/demo-video',
);

double _smooth(double t) {
  t = t.clamp(0, 1);
  return t * t * (3 - 2 * t);
}

class _WalkRoute {
  static const points = [
    ui.Offset(0, 3),
    ui.Offset(2.5, 4),
    ui.Offset(4.5, 5.5),
    ui.Offset(6.5, 1.3),
    ui.Offset(3, -1.7),
    ui.Offset(0, -1.1),
    ui.Offset(-2, 0),
    ui.Offset(-.5, 2.2),
  ];
  int waypoint = 0;

  void advance(DemoModel model, double seconds, {required bool walking}) {
    // Four ordinary physics steps per exported frame, using the same analogue
    // direction inputs as World.update. No player position is assigned.
    const dt = 1 / 120;
    for (var i = 0; i < (seconds / dt).round(); i++) {
      double x = 0, z = 0;
      if (walking && waypoint < points.length) {
        final p = points[waypoint];
        final dx = p.dx - model.world.player.x;
        final dz = p.dy - model.world.player.z;
        final distance = math.sqrt(dx * dx + dz * dz);
        if (distance < .16) {
          waypoint++;
        } else {
          x = dx / distance;
          z = dz / distance;
        }
      }
      model.world.update(dt, x, z);
    }
  }
}

class _CaptureTour {
  final DemoModel model;
  final _route = _WalkRoute();
  bool _enteredLab = false;

  _CaptureTour(this.model);

  void advance(int frame, double t) {
    if (t < 9) {
      _playground(frame, t);
    } else {
      _lab(t);
    }
    model.time = t;
  }

  void _playground(int frame, double t) {
    if (frame > 0) {
      _route.advance(model, 1 / _fps, walking: t < 6);
    }
    model.tab = DemoTab.playground;
    model.selectMode(t < 6 ? RenderMode.hiddenLine : RenderMode.qi);
    final walkMotion = _smooth(t / 6);
    final orbitMotion = _smooth((t - 6) / 3);
    model.yaw = t < 6 ? .42 - .50 * walkMotion : -.08 + .95 * orbitMotion;
    model.pitch = t < 6 ? .62 + .06 * walkMotion : .68 - .17 * orbitMotion;
    final startZoom = _portrait ? 26.5 : 29.0;
    model.zoom = t < 6 ? startZoom + walkMotion : startZoom + 1;
  }

  void _lab(double t) {
    if (!_enteredLab) {
      model.selectTab(DemoTab.lab);
      model.scene = LabScene.overlappingSolids;
      model.mode = RenderMode.qi;
      _enteredLab = true;
    }
    final labMotion = _smooth((t - 9) / (1 - 1 / _fps));
    model.yaw = -.12 + .24 * labMotion;
    model.pitch = .12;
    model.zoom = 14;
    model.probe = .04 + .92 * labMotion;
  }
}

Future<void> _captureFrame(
  DemoPainter painter,
  Directory frames,
  int frame,
) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)
    ..scale(_width / _logicalWidth, _height / _logicalHeight);
  painter.paint(canvas, const ui.Size(_logicalWidth, _logicalHeight));
  final picture = recorder.endRecording();
  final image = await picture.toImage(_width, _height);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  final file = File(
    '${frames.path}/frame_${frame.toString().padLeft(4, '0')}.png',
  );
  await file.writeAsBytes(bytes!.buffer.asUint8List());
  image.dispose();
  picture.dispose();
}

Future<void> _loadFonts() async {
  final loader = FontLoader('Roboto');
  for (final name in ['Regular', 'Medium', 'Bold']) {
    final bytes = await File('assets/fonts/Roboto-$name.ttf').readAsBytes();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'capture ten-second Canvas demo without the paper tab',
    () async {
      await _loadFonts();
      final output = Directory(_output)..createSync(recursive: true);
      final frames = Directory('${output.path}/frames')
        ..createSync(recursive: true);
      final model = DemoModel(
        initialUri: Uri.parse('https://capture.invalid/'),
      );
      final painter = DemoPainter(model);
      final tour = _CaptureTour(model);
      final records = <Map<String, Object>>[];
      for (var frame = 0; frame < _frameCount; frame++) {
        final t = frame / _fps;
        tour.advance(frame, t);
        expect(
          model.tab,
          isNot(DemoTab.paper),
          reason: 'The paper must never appear',
        );
        expect(model.world.player.y, greaterThanOrEqualTo(0));
        await _captureFrame(painter, frames, frame);
        records.add({
          'frame': frame,
          'seconds': t,
          'tab': model.tab == DemoTab.playground ? 'playground' : 'lab',
          'mode': model.mode.name,
          'player': [
            model.world.player.x,
            model.world.player.y,
            model.world.player.z,
          ],
          'coins': model.world.collectedCoins,
          'yaw': model.yaw,
          'pitch': model.pitch,
          'zoom': model.zoom,
        });
        if (frame % 30 == 0 || frame == _frameCount - 1) {
          // ignore: avoid_print
          print('Captured ${frame + 1}/$_frameCount frames');
        }
      }
      await File('${output.path}/capture.json').writeAsString(
        const JsonEncoder.withIndent('  ').convert({
          'source': 'Actual DemoPainter and World physics, captured offline',
          'width': _width,
          'height': _height,
          'logical_width': _logicalWidth,
          'logical_height': _logicalHeight,
          'fps': _fps,
          'frames': _frameCount,
          'duration_seconds': _frameCount / _fps,
          'shot_plan': [
            {'start': 0, 'end': 6, 'shot': 'Visible Only playground walk'},
            {'start': 6, 'end': 9, 'shot': 'QI playground orbit'},
            {'start': 9, 'end': 10, 'shot': 'QI lab probe sweep'},
          ],
          'records': records,
        }),
      );
      if (_frameCount == 300) {
        expect(model.world.collectedCoins, greaterThanOrEqualTo(3));
      }
      model.dispose();
    },
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
