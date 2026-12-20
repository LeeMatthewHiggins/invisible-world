// Local-only browser benchmark. Build with:
// flutter build web --release --csp --no-web-resources-cdn --target tool/render_benchmark.dart --output build/benchmark
// Serve build/benchmark, then open it in a foreground browser tab. Results are
// drawn on Canvas and logged as JSON. This file is not the deployed app entry.
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:invisible_world/geometry.dart';
import 'package:invisible_world/main.dart' show DemoModel, DemoPainter;

const _warmup = 8;
const _samples = int.fromEnvironment(
  'RENDER_BENCHMARK_SAMPLES',
  defaultValue: 24,
);
const _label = String.fromEnvironment(
  'RENDER_BENCHMARK_LABEL',
  defaultValue: 'current',
);
const _size = Size(951, 610);
const _runtime = bool.fromEnvironment('dart.tool.dart2wasm')
    ? 'dart2wasm'
    : 'dart2js';

void main() => runApp(
  const Directionality(textDirection: TextDirection.ltr, child: _Benchmark()),
);

class _Case {
  final bool underside;
  final RenderMode mode;
  const _Case(this.underside, this.mode);
  String get name =>
      '${underside ? 'underside paused orbit' : 'above animated'}/${mode.name}';
}

const _cases = [
  _Case(false, RenderMode.wireframe),
  _Case(false, RenderMode.hiddenLine),
  _Case(false, RenderMode.qi),
  _Case(true, RenderMode.wireframe),
  _Case(true, RenderMode.hiddenLine),
  _Case(true, RenderMode.qi),
];

class _Benchmark extends StatefulWidget {
  const _Benchmark();
  @override
  State<_Benchmark> createState() => _BenchmarkState();
}

class _BenchmarkState extends State<_Benchmark> {
  int scenario = 0, frame = -_warmup, previousStart = 0;
  final clock = Stopwatch()..start();
  final cpu = <int>[], intervals = <int>[];
  final results = <Map<String, Object>>[];
  late DemoModel model;
  late DemoPainter painter;
  bool get complete => scenario >= _cases.length;
  @override
  void initState() {
    super.initState();
    _newCase();
  }

  void _newCase() {
    model = DemoModel();
    final current = _cases[scenario];
    if (current.underside) model.inspectUnderside();
    model.selectMode(current.mode);
    painter = DemoPainter(model);
    previousStart = 0;
  }

  void _next(int duration, int start) {
    if (!mounted || complete) return;
    if (frame >= 0) {
      cpu.add(duration);
      if (previousStart != 0) intervals.add(start - previousStart);
    }
    previousStart = start;
    frame++;
    if (frame == _samples) {
      List<int> sorted(List<int> values) => [...values]..sort();
      final c = sorted(cpu), f = sorted(intervals);
      double ms(int micros) => micros / 1000;
      double median(List<int> v) => ms(v[v.length ~/ 2]);
      double p95(List<int> v) => ms(v[(v.length * .95).ceil() - 1]);
      final result = <String, Object>{
        'label': _label,
        'runtime': _runtime,
        'scenario': _cases[scenario].name,
        'samples': cpu.length,
        'viewport': '951x610',
        'cpu_median_ms': median(c),
        'cpu_p95_ms': p95(c),
        'cpu_mean_ms': ms(c.reduce((a, b) => a + b)) / c.length,
        'frame_median_ms': median(f),
        'frame_p95_ms': p95(f),
        'faces': model.stats.faces,
        'edges': model.stats.edges,
        'visible': model.stats.visible,
        'hidden': model.stats.hidden,
      };
      results.add(result);
      debugPrint('RENDER_WEB_BENCHMARK ${jsonEncode(result)}');
      model.dispose();
      scenario++;
      frame = -_warmup;
      cpu.clear();
      intervals.clear();
      if (!complete) _newCase();
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xff101d2c),
    child: Center(
      child: FittedBox(
        child: SizedBox.fromSize(
          size: _size,
          child: CustomPaint(painter: _BenchmarkPainter(this)),
        ),
      ),
    ),
  );
  @override
  void dispose() {
    if (!complete) model.dispose();
    super.dispose();
  }
}

class _BenchmarkPainter extends CustomPainter {
  final _BenchmarkState state;
  _BenchmarkPainter(this.state);
  void text(
    Canvas canvas,
    String value,
    double y, {
    double size = 17,
    Color color = const Color(0xffe6fff6),
  }) {
    final p = TextPainter(
      text: TextSpan(
        text: value,
        style: TextStyle(fontFamily: 'Roboto', fontSize: size, color: color),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 895);
    p.paint(canvas, Offset(28, y));
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (!state.complete) {
      final current = _cases[state.scenario];
      state.model.yaw =
          (current.underside ? .09599310885968812 : .42) + state.frame * .003;
      if (!current.underside) state.model.tick(1 / 60);
      final start = state.clock.elapsedMicroseconds;
      state.painter.paint(canvas, size);
      final duration = state.clock.elapsedMicroseconds - start;
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, 951, 76),
        Paint()..color = const Color(0xff101d2c),
      );
      text(canvas, '$_label — ${current.name}', 10, size: 19);
      text(
        canvas,
        'Frame ${state.frame < 0 ? 'warm-up ${state.frame + _warmup + 1}/$_warmup' : '${state.frame + 1}/$_samples'} · CPU ${(duration / 1000).toStringAsFixed(2)} ms',
        42,
        size: 15,
      );
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => state._next(duration, start),
      );
      return;
    }
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xff101d2c),
    );
    text(
      canvas,
      'RENDER BENCHMARK COMPLETE — $_label ($_runtime)',
      24,
      size: 25,
    );
    text(
      canvas,
      '$_samples measured frames/case · 8 warm-ups · fixed 951×610 Canvas · no reduced geometry',
      62,
      size: 15,
    );
    text(
      canvas,
      'CPU = full demo Canvas recording. Frame interval includes browser scheduling; keep tab foreground.',
      85,
      size: 14,
    );
    double y = 124;
    for (final result in state.results) {
      String value(String key) => (result[key] as double).toStringAsFixed(2);
      text(canvas, result['scenario']! as String, y, size: 18);
      text(
        canvas,
        'CPU median ${value('cpu_median_ms')} ms · p95 ${value('cpu_p95_ms')} ms · mean ${value('cpu_mean_ms')} ms',
        y + 25,
        size: 15,
      );
      text(
        canvas,
        'Frame median ${value('frame_median_ms')} ms · p95 ${value('frame_p95_ms')} ms · edges ${result['edges']} · spans ${result['visible']}/${result['hidden']}',
        y + 46,
        size: 14,
        color: const Color(0xff9bb4c9),
      );
      y += 76;
    }
  }

  @override
  bool shouldRepaint(_BenchmarkPainter oldDelegate) => true;
}
