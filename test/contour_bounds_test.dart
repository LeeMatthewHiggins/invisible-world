import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:invisible_world/geometry.dart';
import 'package:invisible_world/material_geometry.dart';
import 'package:invisible_world/renderer.dart';
import 'package:invisible_world/world.dart';

import 'support/legacy_island_fixture.dart';

const _white = Color(0xffffffff);

typedef _PointKey = (double, double, double);
typedef _Segment = (V3, V3);

_PointKey _key(V3 p) => (p.x, p.y, p.z);

class _Boundary {
  final V3 a, b;
  final List<Face3> adjacent;
  _Boundary(this.a, this.b, Face3 face) : adjacent = [face];
}

// Collect the same physical edge domain as the renderer, independently of
// its private topology and candidate-search structures.
List<_Segment> _materialEdges(List<Face3> faces, V3 eye) {
  final edges = <(_PointKey, _PointKey), _Boundary>{};
  for (final face in faces) {
    for (final loop in face.boundaries) {
      for (var i = 0; i < loop.length; i++) {
        final a = loop[i], b = loop[(i + 1) % loop.length];
        final key = (_key(a), _key(b)), reverse = (_key(b), _key(a));
        final existing = edges[key] ?? edges[reverse];
        if (existing == null) {
          edges[key] = _Boundary(a, b, face);
        } else {
          existing.adjacent.add(face);
        }
      }
    }
  }
  return [
    for (final edge in edges.values)
      if (edge.adjacent.any(
            (f) => f.normal.dot(eye - f.vertices.first) > 1e-7,
          ) &&
          !(edge.adjacent.length == 2 &&
              (edge.adjacent[0].normal - edge.adjacent[1].normal).length <
                  1e-7))
        (edge.a, edge.b),
  ];
}

List<Face3> _physicalFaces(List<Face3> input, V3 eye) => [
  for (final face in input)
    if (face.tag != 'shadow')
      if (face.doubleSided && face.normal.dot(eye - face.vertices.first) < 0)
        Face3(
          face.vertices.reversed.toList(),
          face.color,
          holes: [for (final hole in face.holes) hole.reversed.toList()],
          unlit: face.unlit,
          tag: face.tag,
        )
      else
        face,
];

Map<String, Object> _traceContents(QiTrace trace) => {
  'seed': trace.seed,
  'spans': [
    for (final span in trace.spans) [span.start, span.end, span.count],
  ],
  'crossings': [
    for (final event in trace.crossings) [event.t, event.change],
  ],
  'reusedEndpoint': trace.reusedEndpoint,
  'endpointCorrection': trace.endpointCorrection,
  'cornerCorrections': trace.cornerCorrections,
  'cornerReseeds': trace.cornerReseeds,
};

class _Coverage {
  int traces = 0, crossings = 0, reusedEndpoints = 0, partitionedEdges = 0;
}

void _compareEdges(
  List<Face3> faces,
  V3 eye,
  List<_Segment> edges,
  String context,
  _Coverage coverage,
) {
  final accelerated = QuantitativeVisibility(faces, eye);
  final linear = QuantitativeVisibility(
    faces,
    eye,
    useContourBounds: false,
    useFaceBounds: false,
  );
  final material = MaterialGeometry(faces);
  expect(accelerated.contourCount, linear.contourCount);
  for (var edgeIndex = 0; edgeIndex < edges.length; edgeIndex++) {
    final (a, b) = edges[edgeIndex];
    final cuts = material.cuts(a, b);
    if (cuts.length > 2) coverage.partitionedEdges++;
    for (var i = 0; i + 1 < cuts.length; i++) {
      // Preserve endpoint reuse exactly as traceMaterialEdge does: proper
      // input intersections introduce new atoms, with new measurements.
      final whole = cuts.length == 2;
      final start = whole ? a : a + (b - a) * cuts[i];
      final end = whole ? b : a + (b - a) * cuts[i + 1];
      final expected = linear.trace(start, end, reuseEndpoint: whole);
      final actual = accelerated.trace(start, end, reuseEndpoint: whole);
      expect(
        _traceContents(actual),
        equals(_traceContents(expected)),
        reason: '$context, edge $edgeIndex, material atom $i',
      );
      coverage.traces++;
      coverage.crossings += actual.crossings.length;
      if (actual.reusedEndpoint) coverage.reusedEndpoints++;
    }
  }
}

V3 _undersideEye(double yaw) => V3(
  math.sin(yaw) * 29 * math.cos(-.35),
  1 + 29 * math.sin(-.35),
  math.cos(yaw) * 29 * math.cos(-.35),
);

void main() {
  test(
    'contour bounds preserve complete full-world traces in both traversal directions',
    () {
      final coverage = _Coverage();
      for (final time in [0.0, .731]) {
        final world = World()..time = time;
        for (final eye in [
          const V3(10, 18, 24),
          _undersideEye(.09599310885968812),
          _undersideEye(2.1),
        ]) {
          final faces = _physicalFaces(world.faces, eye);
          final edges = _materialEdges(faces, eye);
          for (final reversed in [false, true]) {
            _compareEdges(
              faces,
              eye,
              reversed
                  ? [for (final edge in edges.reversed) (edge.$2, edge.$1)]
                  : edges,
              'time $time, eye ${_key(eye)}, reverse $reversed',
              coverage,
            );
          }
        }
      }
      expect(coverage.traces, greaterThan(2500));
      expect(coverage.crossings, greaterThan(100));
      expect(coverage.reusedEndpoints, greaterThan(100));
      expect(coverage.partitionedEdges, greaterThan(0));
    },
  );

  test(
    'contour bounds preserve close sheets, almost straight boundaries and contour rays',
    () {
      final coverage = _Coverage();
      for (final scale in [1e-5, 1.0, 1e5]) {
        for (final translation in [0.0, 1e6]) {
          V3 at(double x, double y, double z) => V3(
            translation + x * scale,
            -translation + y * scale,
            translation + z * scale,
          );
          final faces = [
            // Enough distinct contours to exercise internal search nodes,
            // with very close depths and tiny departures from straight edges.
            for (var i = 0; i < 24; i++)
              Face3([
                at(-1 + i * .013, -1, 5 + i * 4e-7),
                at(i * .013, -1 - 1e-13, 5 + i * 4e-7),
                at(1 + i * .013, -1, 5 + i * 4e-7),
                at(1 + i * .013, 1, 5 + i * 4e-7),
                at(-1 + i * .013, 1, 5 + i * 4e-7),
              ], _white),
          ];
          for (final offset in [-1e-12, 0.0, 1e-12]) {
            final eye = at(offset, -offset, 10);
            final edges = <_Segment>[
              for (final y in [-2 - 1e-12, -2.0, -2 + 1e-12, .1, 2.0])
                (at(-4, y, 0), at(4, y, 0)),
              // Repeated endpoints also exercise contour-ray cache and
              // transfer eligibility, including points exactly on a ray.
              (at(-2, -2, 0), at(2, 2, 0)),
              (at(2, 2, 0), at(-4, .1, 0)),
              (at(-4, .1, 0), at(4, .1, 0)),
            ];
            for (final reversed in [false, true]) {
              _compareEdges(
                faces,
                eye,
                reversed
                    ? [for (final edge in edges.reversed) (edge.$2, edge.$1)]
                    : edges,
                'scale $scale, translation $translation, eye offset $offset, '
                'reverse $reversed',
                coverage,
              );
            }
          }
        }
      }
      expect(coverage.traces, greaterThan(250));
      expect(coverage.crossings, greaterThan(100));
    },
  );

  test('bounds preserve the five-face vertex correction and metadata', () {
    final faces = legacyIslandFixture();
    const vertex = V3(-9.86803681144212, -2.4, .22250000000000103);
    const incoming = V3(-11.087681810609125, -.24, .25000000000000117);
    const outgoing = V3(-9.873012101805354, -.24, 3.377660718472888);
    final coverage = _Coverage();
    _compareEdges(
      faces,
      _undersideEye(math.pi / 45),
      const [
        (incoming, vertex),
        (vertex, outgoing),
        (outgoing, vertex),
        (vertex, incoming),
      ],
      'five-face corner',
      coverage,
    );
    expect(coverage.reusedEndpoints, greaterThan(0));
  });

  test(
    'antipodal contour planes preserve signed-zero and shared-ray cases',
    () {
      final coverage = _Coverage();
      final faces = [
        for (var i = 0; i < 32; i++)
          Face3([
            // Oppositely directed edges at x=+/-0 lie in the same eye plane,
            // but belong to separate faces at different depths. Their contour
            // normals are antipodal, with zero y/z components. The distant
            // endpoints align in projection too, exercising corner-ray cases.
            V3(
              i.isEven ? -1 : -0.0,
              -(10 - (5 + i * .0625)) * .2,
              5 + i * .0625,
            ),
            V3(i.isEven ? 0.0 : 1, -(10 - (5 + i * .0625)) * .2, 5 + i * .0625),
            V3(i.isEven ? 0.0 : 1, (10 - (5 + i * .0625)) * .2, 5 + i * .0625),
            V3(
              i.isEven ? -1 : -0.0,
              (10 - (5 + i * .0625)) * .2,
              5 + i * .0625,
            ),
          ], _white),
      ];
      for (final zero in [0.0, -0.0]) {
        final eye = V3(zero, zero, 10);
        final edges = <_Segment>[
          for (final y in [-2 - 1e-12, -2.0, zero, 2.0, 2 + 1e-12])
            (V3(-4, y, 0), V3(4, y, 0)),
          (V3(-4, zero, 0), V3(zero, zero, 0)),
          (V3(zero, zero, 0), V3(4, zero, 0)),
          (V3(zero, zero, 0), V3(zero, 3, 0)),
        ];
        for (final reversed in [false, true]) {
          _compareEdges(
            faces,
            eye,
            reversed
                ? [for (final edge in edges.reversed) (edge.$2, edge.$1)]
                : edges,
            'antipodal planes, zero $zero, reverse $reversed',
            coverage,
          );
        }
      }
      expect(coverage.traces, 32);
      expect(coverage.crossings, greaterThan(0));
    },
  );
}
