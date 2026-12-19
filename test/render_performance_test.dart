// Opt-in: flutter test test/render_performance_test.dart --dart-define=RENDER_BENCHMARK=true --reporter expanded
// Measures CPU Canvas recording in the test VM, not browser/GPU raster time.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:invisible_world/geometry.dart';
import 'package:invisible_world/main.dart' show DemoModel, DemoPainter;
import 'package:invisible_world/material_geometry.dart';
import 'package:invisible_world/renderer.dart';
import 'package:invisible_world/world.dart';

const _enabled = bool.fromEnvironment('RENDER_BENCHMARK');
const _warmup = 4, _samples = 24;
const _viewport = Rect.fromLTWH(0, 76, 951, 470);

Camera3 _camera(bool underside, int frame) {
  final yaw = (underside ? .09599310885968812 : .42) + frame * .003;
  final pitch = underside ? -.35 : .62;
  final target = underside ? const V3(0, 1, 0) : const V3(0, 1, .2);
  return Camera3(
    target +
        V3(
          math.sin(yaw) * math.cos(pitch) * 29,
          math.sin(pitch) * 29,
          math.cos(yaw) * math.cos(pitch) * 29,
        ),
    target,
    focal: 470 * 1.37,
  );
}

void _report(
  String scenario,
  String stage,
  List<int> times, [
  Map<String, Object> metadata = const {},
]) {
  times.sort();
  debugPrint(
    jsonEncode({
      'benchmark': scenario,
      'stage': stage,
      'samples': times.length,
      'median_us': times[times.length ~/ 2],
      'p95_us': times[(times.length * .95).ceil() - 1],
      ...metadata,
    }),
  );
}

String _point(V3 p) =>
    '${p.x == 0 ? 0 : p.x},${p.y == 0 ? 0 : p.y},${p.z == 0 ? 0 : p.z}';
String _edge(V3 a, V3 b) {
  final aa = _point(a), bb = _point(b);
  return aa.compareTo(bb) < 0 ? '$aa/$bb' : '$bb/$aa';
}

List<(V3, V3)> _materialEdges(List<Face3> faces, V3 eye) {
  final adjacent = <String, (V3, V3, List<Face3>)>{};
  for (final face in faces) {
    for (final loop in face.boundaries) {
      for (var i = 0; i < loop.length; i++) {
        final a = loop[i], b = loop[(i + 1) % loop.length];
        adjacent.putIfAbsent(_edge(a, b), () => (a, b, [])).$3.add(face);
      }
    }
  }
  return [
    for (final e in adjacent.values)
      if (e.$3.any((f) => f.normal.dot(eye - f.vertices.first) > 1e-7) &&
          !(e.$3.length == 2 &&
              (e.$3[0].normal - e.$3[1].normal).length < 1e-7))
        (e.$1, e.$2),
  ];
}

List<Face3> _oriented(List<Face3> faces, V3 eye) => [
  for (final f in faces)
    if (f.tag != 'shadow')
      if (f.doubleSided && f.normal.dot(eye - f.vertices.first) < 0)
        Face3(
          f.vertices.reversed.toList(),
          f.color,
          holes: [for (final h in f.holes) h.reversed.toList()],
          unlit: f.unlit,
          tag: f.tag,
        )
      else
        f,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('opt-in actual-world rendering benchmark', () {
    for (final underside in [false, true]) {
      for (final mode in [
        RenderMode.shaded,
        RenderMode.hiddenLine,
        RenderMode.qi,
      ]) {
        final world = World(), renderer = CanvasRenderer();
        final buildTimes = <int>[], drawTimes = <int>[];
        var stats = const RenderStats();
        for (var i = -_warmup; i < _samples; i++) {
          world.update(1 / 60, 0, 0);
          final timer = Stopwatch()..start();
          final faces = world.faces;
          final buildUs = timer.elapsedMicroseconds;
          final recorder = PictureRecorder(), camera = _camera(underside, i);
          final canvas = Canvas(recorder);
          timer.reset();
          stats = renderer.draw(canvas, _viewport, faces, camera, mode);
          final picture = recorder.endRecording();
          final drawUs = timer.elapsedMicroseconds;
          picture.dispose();
          if (i >= 0) {
            buildTimes.add(buildUs);
            drawTimes.add(drawUs);
          }
        }
        final name = '${underside ? 'underside' : 'above'}/${mode.name}';
        _report(name, 'world_faces', buildTimes);
        _report(name, 'canvas_record', drawTimes, {
          'faces': stats.faces,
          'edges': stats.edges,
          'visible': stats.visible,
          'hidden': stats.hidden,
        });
        expect(stats.faces, greaterThan(0));

        final model = DemoModel()..mode = mode;
        if (underside) {
          model.inspectUnderside();
          model.mode = mode;
        }
        final painter = DemoPainter(model), wholeTimes = <int>[];
        for (var i = -_warmup; i < _samples; i++) {
          model.yaw = (underside ? .09599310885968812 : .42) + i * .003;
          if (!underside) model.tick(1 / 60);
          final recorder = PictureRecorder(), timer = Stopwatch()..start();
          painter.paint(Canvas(recorder), const Size(951, 610));
          final picture = recorder.endRecording();
          final elapsed = timer.elapsedMicroseconds;
          picture.dispose();
          if (i >= 0) wholeTimes.add(elapsed);
        }
        _report(
          name,
          underside ? 'whole_demo_paused_orbit' : 'whole_demo_animated',
          wholeTimes,
        );
        model.dispose();
      }
      // Public preparation/solver APIs, all front material edges, no viewport
      // culling. traceMaterialEdge includes partitioning; cuts are also timed
      // separately to distinguish preparation overhead from QI propagation.
      final world = World();
      final prepTimes = <int>[],
          setupTimes = <int>[],
          cutTimes = <int>[],
          traceTimes = <int>[];
      var spanCount = 0, edgeCount = 0;
      for (var i = -_warmup; i < _samples; i++) {
        world.update(1 / 60, 0, 0);
        final eye = _camera(underside, i).position;
        final faces = _oriented(world.faces, eye);
        final edges = _materialEdges(faces, eye);
        final timer = Stopwatch()..start();
        final material = MaterialGeometry(faces);
        final prepUs = timer.elapsedMicroseconds;
        timer.reset();
        final visibility = QuantitativeVisibility(faces, eye);
        final setupUs = timer.elapsedMicroseconds;
        timer.reset();
        for (final e in edges) {
          material.cuts(e.$1, e.$2);
        }
        final cutUs = timer.elapsedMicroseconds;
        timer.reset();
        spanCount = 0;
        for (final e in edges) {
          spanCount += traceMaterialEdge(
            visibility,
            material,
            e.$1,
            e.$2,
          ).length;
        }
        final traceUs = timer.elapsedMicroseconds;
        edgeCount = edges.length;
        if (i >= 0) {
          prepTimes.add(prepUs);
          setupTimes.add(setupUs);
          cutTimes.add(cutUs);
          traceTimes.add(traceUs);
        }
      }
      final name = '${underside ? 'underside' : 'above'}/pipeline';
      _report(name, 'material_prepare', prepTimes);
      _report(name, 'visibility_setup', setupTimes);
      _report(name, 'all_edge_cuts', cutTimes);
      _report(name, 'all_edge_trace_including_cuts', traceTimes, {
        'edges': edgeCount,
        'spans': spanCount,
      });
      expect(spanCount, greaterThan(0));
    }
  }, skip: !_enabled);
}
