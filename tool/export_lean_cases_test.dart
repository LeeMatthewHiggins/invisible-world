// Run explicitly: flutter test tool/export_lean_cases_test.dart --reporter expanded
// Optional runtime output path: LEAN_CASES_OUTPUT=/path/to/DartCases.lean
// Exports bounded conformance cases, not a universal proof of Dart geometry.
import 'dart:convert';
import 'dart:io' as io;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:invisible_world/geometry.dart';
import 'package:invisible_world/material_geometry.dart';
import 'package:invisible_world/renderer.dart';
import 'package:invisible_world/world.dart';

typedef _Segment = (V3, V3);
typedef _ExpectedSpan = (double, double, int);
typedef _ExpectedEvent = (double, int);
typedef _IndexSettings = ({bool contours, bool faces});

const _settings = <_IndexSettings>[
  (contours: false, faces: false),
  (contours: false, faces: true),
  (contours: true, faces: false),
  (contours: true, faces: true),
];

String _bits(double value) {
  final bytes = ByteData(8)..setFloat64(0, value, Endian.big);
  return ((BigInt.from(bytes.getUint32(0, Endian.big)) << 32) |
          BigInt.from(bytes.getUint32(4, Endian.big)))
      .toString();
}

String _settingName(_IndexSettings settings) =>
    'contourBounds=${settings.contours}, faceBounds=${settings.faces}';

QuantitativeVisibility _engine(
  List<Face3> faces,
  V3 eye,
  _IndexSettings settings,
) => QuantitativeVisibility(
  faces,
  eye,
  useContourBounds: settings.contours,
  useFaceBounds: settings.faces,
);

Object _traceData(QiTrace trace) => [
  trace.seed,
  [for (final event in trace.crossings) (_bits(event.t), event.change)],
  [
    for (final span in trace.spans)
      (_bits(span.start), _bits(span.end), span.count),
  ],
  trace.reusedEndpoint,
  trace.endpointCorrection,
  trace.cornerCorrections,
  trace.cornerReseeds,
];

void _expectOrderedEvents(QiTrace trace, String name) {
  expect(trace.seed, greaterThanOrEqualTo(0), reason: name);
  var previous = 0.0;
  for (final event in trace.crossings) {
    expect(event.t.isFinite, isTrue, reason: name);
    expect(event.t, greaterThan(previous), reason: name);
    expect(event.t, lessThan(1), reason: name);
    expect(event.change, isNot(0), reason: name);
    previous = event.t;
  }
}

class _Export {
  final output = StringBuffer('''import InvisibleWorld.Sweep
import AuditTools

open InvisibleWorld.Sweep

namespace InvisibleWorld.DartCases

-- Generated from actual QuantitativeVisibility.trace results.
-- Positions are exact IEEE-754 binary64 bit patterns, not rounded decimals.
-- These finite cases check sweep conformance, not geometric correctness in general.

''');
  int traces = 0, events = 0, positiveEvents = 0, negativeEvents = 0;
  int corners = 0, transfers = 0, positiveTransfers = 0, negativeTransfers = 0;
  int partitionedEdges = 0, worldTraces = 0;
  int indexedWorldEngines = 0;

  void add(String name, QiTrace trace, {bool world = false}) {
    _expectOrderedEvents(trace, name);
    expect(trace.spans, isNotEmpty, reason: name);
    for (final span in trace.spans) {
      expect(span.start.isFinite && span.end.isFinite, isTrue, reason: name);
      expect(span.start, inInclusiveRange(0, 1), reason: name);
      expect(span.end, inInclusiveRange(span.start, 1), reason: name);
      expect(span.count, greaterThanOrEqualTo(0), reason: name);
    }
    traces++;
    if (world) worldTraces++;
    events += trace.crossings.length;
    positiveEvents += trace.crossings.where((event) => event.change > 0).length;
    negativeEvents += trace.crossings.where((event) => event.change < 0).length;
    corners += trace.cornerCorrections;
    if (trace.reusedEndpoint) transfers++;
    if (trace.endpointCorrection > 0) positiveTransfers++;
    if (trace.endpointCorrection < 0) negativeTransfers++;
    final crossings = trace.crossings
        .map((event) => '⟨${_bits(event.t)}, ${event.change}⟩')
        .join(', ');
    final spans = trace.spans
        .map(
          (span) => '⟨${_bits(span.start)}, ${_bits(span.end)}, ${span.count}⟩',
        )
        .join(', ');
    final id = traces.toString().padLeft(4, '0');
    final finish = _bits(1), start = _bits(0);
    output
      ..writeln(
        '-- $name; corner corrections=${trace.cornerCorrections}, '
        'endpoint reused=${trace.reusedEndpoint}, '
        'endpoint correction=${trace.endpointCorrection}',
      )
      ..writeln('theorem trace_$id : sweep $finish $start (${trace.seed})')
      ..writeln('    [$crossings] = [$spans] := by decide\n')
      ..writeln('theorem ordered_$id : orderedCuts $finish $start')
      ..writeln('    [$crossings] := by')
      ..writeln('  simp only [orderedCuts]')
      ..writeln('  decide\n')
      ..writeln('theorem partition_$id : partition $start $finish')
      ..writeln('    [$spans] := by')
      ..writeln('  rw [← trace_$id]')
      ..writeln(
        '  exact sweep_partition $finish $start (${trace.seed}) '
        '[$crossings] ordered_$id\n',
      );
  }

  Map<String, int> get coverage => {
    'traces': traces,
    'worldTraces': worldTraces,
    'events': events,
    'positiveEvents': positiveEvents,
    'negativeEvents': negativeEvents,
    'cornerCorrections': corners,
    'endpointTransfers': transfers,
    'positiveEndpointCorrections': positiveTransfers,
    'negativeEndpointCorrections': negativeTransfers,
    'partitionedEdges': partitionedEdges,
    'indexedWorldEngines': indexedWorldEngines,
  };
}

class _Probe {
  final V3 a, b;
  final List<_ExpectedSpan> spans;
  final List<_ExpectedEvent> events;
  final int corners, correction;
  final bool reused;
  final double parameterTolerance;
  const _Probe(
    this.a,
    this.b,
    this.spans,
    this.events, {
    this.corners = 0,
    this.correction = 0,
    this.reused = false,
    this.parameterTolerance = 0,
  });

  void _checkParameter(double actual, double expected, String name) => expect(
    actual,
    parameterTolerance == 0
        ? equals(expected)
        : closeTo(expected, parameterTolerance),
    reason: name,
  );

  void check(QiTrace trace, String name) {
    // Analytic expectations are independent of production events. Exact
    // fixtures require equality; explicitly rounded fixtures use a tolerance
    // only for parameters. Counts, signs and metadata always remain exact.
    expect(trace.seed, spans.first.$3, reason: name);
    expect(trace.spans, hasLength(spans.length), reason: name);
    for (var i = 0; i < spans.length; i++) {
      _checkParameter(trace.spans[i].start, spans[i].$1, name);
      _checkParameter(trace.spans[i].end, spans[i].$2, name);
      expect(trace.spans[i].count, spans[i].$3, reason: name);
    }
    expect(trace.crossings, hasLength(events.length), reason: name);
    for (var i = 0; i < events.length; i++) {
      _checkParameter(trace.crossings[i].t, events[i].$1, name);
      expect(trace.crossings[i].change, events[i].$2, reason: name);
    }
    expect(trace.cornerCorrections, corners, reason: name);
    expect(trace.cornerReseeds, 0, reason: name);
    expect(trace.endpointCorrection, correction, reason: name);
    expect(trace.reusedEndpoint, reused, reason: name);
  }
}

Face3 _sheet(double left, double right, double z) =>
    Face3([V3(left, -1, z), V3(right, -1, z), V3(right, 1, z), V3(left, 1, z)]);

// A closed extrusion of an L-shaped boundary. The reentrant vertical edge
// gives both Figure 6 endpoint corrections without using production builders.
List<Face3> _cornerSolid() {
  const outline = [
    (0.0, 0.0),
    (2.0, 0.0),
    (2.0, 1.0),
    (1.0, 1.0),
    (1.0, 2.0),
    (0.0, 2.0),
  ];
  final bottom = [for (final p in outline) V3(p.$1, -1, p.$2)];
  final top = [for (final p in outline) V3(p.$1, 1, p.$2)];
  return [
    Face3(bottom),
    Face3(top.reversed.toList()),
    for (var i = 0; i < outline.length; i++)
      Face3([
        bottom[i],
        top[i],
        top[(i + 1) % outline.length],
        bottom[(i + 1) % outline.length],
      ]),
  ];
}

void _simpleScene(
  _Export export,
  String name,
  List<Face3> faces,
  List<_Probe> probes, {
  V3 eye = const V3(0, 0, 8),
}) {
  for (final settings in _settings) {
    final engine = _engine(faces, eye, settings);
    for (var i = 0; i < probes.length; i++) {
      final probe = probes[i];
      final context = '$name/$i, ${_settingName(settings)}';
      final trace = engine.trace(probe.a, probe.b);
      probe.check(trace, context);
      export.add(context, trace);
    }
  }
}

void _exportSimpleScenes(_Export export) {
  const left = V3(-4, 0, 0), center = V3(0, 0, 0), right = V3(4, 0, 0);
  _simpleScene(export, 'empty', [], const [
    _Probe(left, right, [(0, 1, 0)], []),
    _Probe(right, left, [(0, 1, 0)], [], reused: true),
  ]);
  // z=4 is halfway from eye z=8 to target z=0. Thus the sheet's
  // x interval [-1, 0] projects to [-2, 0], or t=[1/4, 1/2].
  _simpleScene(
    export,
    'asymmetric sheet',
    [_sheet(-1, 0, 4)],
    const [
      _Probe(
        left,
        right,
        [(0, .25, 0), (.25, .5, 1), (.5, 1, 0)],
        [(.25, 1), (.5, -1)],
      ),
      _Probe(
        right,
        left,
        [(0, .5, 0), (.5, .75, 1), (.75, 1, 0)],
        [(.5, 1), (.75, -1)],
        reused: true,
      ),
    ],
  );
  // The farther sheet projects to x=[-2,2], the nearer one to [0,2].
  // Their shared projected right boundary produces one grouped change of -2.
  _simpleScene(
    export,
    'stacked sheets',
    [_sheet(-1, 1, 4), _sheet(0, .5, 6)],
    const [
      _Probe(
        left,
        right,
        [(0, .25, 0), (.25, .5, 1), (.5, .75, 2), (.75, 1, 0)],
        [(.25, 1), (.5, 1), (.75, -2)],
      ),
      _Probe(
        right,
        left,
        [(0, .25, 0), (.25, .5, 2), (.5, .75, 1), (.75, 1, 0)],
        [(.25, 2), (.5, -1), (.75, -1)],
        reused: true,
      ),
    ],
  );
  _simpleScene(
    export,
    'connected sheet edges',
    [_sheet(-1, 1, 4)],
    const [
      _Probe(left, center, [(0, .5, 0), (.5, 1, 1)], [(.5, 1)]),
      _Probe(center, right, [(0, .5, 1), (.5, 1, 0)], [(.5, -1)], reused: true),
    ],
  );
  _simpleScene(
    export,
    'corner tangent',
    [_sheet(-1, 1, 4)],
    const [
      _Probe(left, V3(0, 4, 0), [(0, 1, 0)], [], corners: 1),
    ],
  );
  _simpleScene(
    export,
    'corner entry',
    [_sheet(-1, 1, 4)],
    const [
      _Probe(
        V3(-4, 4, 0),
        center,
        [(0, .5, 0), (.5, 1, 1)],
        [(.5, 1)],
        corners: 1,
      ),
      _Probe(
        center,
        V3(-4, 4, 0),
        [(0, .5, 1), (.5, 1, 0)],
        [(.5, -1)],
        corners: 1,
        reused: true,
      ),
    ],
  );
  const outer = V3(2, 1, 1), corner = V3(1, 1, 1), inner = V3(1, -1, 1);
  _simpleScene(export, 'external to internal', _cornerSolid(), const [
    _Probe(outer, corner, [(0, 1, 0)], []),
    _Probe(corner, inner, [(0, 1, 1)], [], correction: 1, reused: true),
  ], eye: const V3(4, 3, -4));
  _simpleScene(export, 'internal to external', _cornerSolid(), const [
    _Probe(inner, corner, [(0, 1, 1)], []),
    _Probe(corner, outer, [(0, 1, 0)], [], correction: -1, reused: true),
  ], eye: const V3(4, 3, -4));
}

void _exportRoundedScenes(_Export export) {
  // Dyadic input does not guarantee exact computed event parameters: normal
  // normalization produces 0.37500000000000006 instead of 3/8 here. Retain
  // these cases to exercise the unproved floating-point layer. The 1e-15
  // tolerance applies only to analytic parameters, never counts/event signs;
  // Lean receives the actual computed bits without snapping or rounding.
  const left = V3(-4, 0, 0), right = V3(4, 0, 0);
  _simpleScene(
    export,
    'rounded asymmetric sheet',
    [_sheet(-1, .5, 4)],
    const [
      _Probe(
        left,
        right,
        [(0, .25, 0), (.25, .625, 1), (.625, 1, 0)],
        [(.25, 1), (.625, -1)],
        parameterTolerance: 1e-15,
      ),
      _Probe(
        right,
        left,
        [(0, .375, 0), (.375, .75, 1), (.75, 1, 0)],
        [(.375, 1), (.75, -1)],
        reused: true,
        parameterTolerance: 1e-15,
      ),
    ],
  );
  _simpleScene(
    export,
    'rounded nested sheets',
    [_sheet(-1, 1, 4), _sheet(-.25, .25, 6)],
    const [
      _Probe(
        left,
        right,
        [
          (0, .25, 0),
          (.25, .375, 1),
          (.375, .625, 2),
          (.625, .75, 1),
          (.75, 1, 0),
        ],
        [(.25, 1), (.375, 1), (.625, -1), (.75, -1)],
        parameterTolerance: 1e-15,
      ),
      _Probe(
        right,
        left,
        [
          (0, .25, 0),
          (.25, .375, 1),
          (.375, .625, 2),
          (.625, .75, 1),
          (.75, 1, 0),
        ],
        [(.25, 1), (.375, 1), (.625, -1), (.75, -1)],
        reused: true,
        parameterTolerance: 1e-15,
      ),
    ],
  );
}

List<Face3> _oriented(List<Face3> faces, V3 eye) => [
  for (final face in faces)
    if (face.doubleSided && face.normal.dot(eye - face.vertices.first) < 0)
      Face3(
        face.vertices.reversed.toList(),
        holes: [for (final hole in face.holes) hole.reversed.toList()],
        tag: face.tag,
      )
    else
      face,
];

List<_Segment> _worldSamples(
  List<Face3> faces,
  V3 eye,
  MaterialGeometry material,
) {
  final engine = QuantitativeVisibility(faces, eye);
  final edges = <_Segment>[
    for (final adjacent in engine.materialEdges)
      if (adjacent.any((edge) => edge.face.normal.dot(eye - edge.a) > 1e-7) &&
          !(adjacent.length == 2 &&
              (adjacent[0].face.normal - adjacent[1].face.normal).length <
                  1e-7))
        (adjacent.first.a, adjacent.first.b),
  ];
  expect(edges.length, greaterThan(8));
  // Spread samples across the entire emitted world, then deliberately include
  // two piercing edges so material partitioning cannot vanish from coverage.
  final indices = {for (var i = 0; i < 8; i++) i * (edges.length - 1) ~/ 7};
  var partitioned = 0;
  for (var i = 0; i < edges.length && partitioned < 2; i++) {
    if (material.cuts(edges[i].$1, edges[i].$2).length > 2) {
      indices.add(i);
      partitioned++;
    }
  }
  return [for (final i in indices.toList()..sort()) edges[i]];
}

void _exportWorldTraversal(
  _Export export,
  List<Face3> faces,
  V3 eye,
  List<_Segment> edges,
  MaterialGeometry material,
  String name,
) {
  final engines = [
    for (final settings in _settings) _engine(faces, eye, settings),
  ];
  for (final engine in engines) {
    // The production contour BVH is created above 24 contours. Every world
    // solve must exceed that threshold, so enabled-index cases exercise it.
    expect(engine.contourCount, greaterThan(24), reason: name);
    if (engine.useContourBounds) export.indexedWorldEngines++;
  }
  for (var edgeIndex = 0; edgeIndex < edges.length; edgeIndex++) {
    final (a, b) = edges[edgeIndex];
    final cuts = material.cuts(a, b);
    final whole = cuts.length == 2;
    if (!whole) export.partitionedEdges++;
    for (var i = 0; i + 1 < cuts.length; i++) {
      final start = whole ? a : a + (b - a) * cuts[i];
      final end = whole ? b : a + (b - a) * cuts[i + 1];
      Object? reference;
      for (var setting = 0; setting < engines.length; setting++) {
        final context =
            '$name, edge=$edgeIndex, atom=$i, '
            '${_settingName(_settings[setting])}';
        final trace = engines[setting].trace(start, end, reuseEndpoint: whole);
        final data = _traceData(trace);
        if (reference == null) {
          reference = data;
        } else {
          expect(data, reference, reason: 'index equivalence: $context');
        }
        export.add(context, trace, world: true);
      }
    }
  }
}

void _exportWorldScenes(_Export export) {
  for (final time in [0.0, .75]) {
    final world = World()..time = time;
    for (final view in const [
      (name: 'above', eye: V3(10, 18, 24)),
      (name: 'underside', eye: V3(2, -9, 27)),
    ]) {
      final faces = _oriented(world.faces, view.eye);
      final material = MaterialGeometry(faces);
      final samples = _worldSamples(faces, view.eye, material);
      for (final reverse in [false, true]) {
        final edges = reverse
            ? [for (final edge in samples.reversed) (edge.$2, edge.$1)]
            : samples;
        _exportWorldTraversal(
          export,
          faces,
          view.eye,
          edges,
          material,
          'world/${view.name}, time=$time, reverse=$reverse',
        );
      }
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('encode binary64 positions without decimal rounding or sign loss', () {
    expect(_bits(0), '0');
    expect(_bits(.5), '4602678819172646912');
    expect(_bits(1), '4607182418800017408');
    expect(_bits(-0.0), '9223372036854775808');
  });
  test('export production QI traces as Lean sweep conformance cases', () async {
    final export = _Export();
    _exportSimpleScenes(export);
    _exportRoundedScenes(export);
    _exportWorldScenes(export);
    expect(export.traces, inInclusiveRange(100, 1000));
    expect(export.worldTraces, greaterThan(100));
    expect(export.positiveEvents, greaterThan(0));
    expect(export.negativeEvents, greaterThan(0));
    expect(export.corners, greaterThan(0));
    expect(export.transfers, greaterThan(0));
    expect(export.positiveTransfers, greaterThan(0));
    expect(export.negativeTransfers, greaterThan(0));
    expect(export.partitionedEdges, greaterThan(0));
    expect(export.indexedWorldEngines, greaterThan(0));
    export.output.writeln('end InvisibleWorld.DartCases\n\n#audit_qi_proofs');
    final output = io.File(
      io.Platform.environment['LEAN_CASES_OUTPUT'] ??
          'formal/Generated/DartCases.lean',
    );
    await output.parent.create(recursive: true);
    await output.writeAsString(export.output.toString());
    debugPrint('LEAN_CONFORMANCE ${jsonEncode(export.coverage)}');
    debugPrint('Wrote ${output.path}');
  });
}
