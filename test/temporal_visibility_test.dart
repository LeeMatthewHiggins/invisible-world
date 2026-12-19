import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:invisible_world/geometry.dart';
import 'package:invisible_world/renderer.dart';
import 'package:invisible_world/world.dart';

import 'support/legacy_island_fixture.dart';

// This reference does NOT call production point membership, clipping, keys,
// contour events, or seed/endpoint bookkeeping. It intersects triangles with
// Moller-Trumbore, deduplicating only coincident ray depths. All tested source
// polygons are independently required to be planar; fans preserve their convex
// boundary. We compare open edge interiors, not ambiguous endpoint limits.
int _directRayCount(V3 eye, V3 p, List<Face3> faces) {
  final ray = p - eye;
  final hits = <double>[];
  for (final face in faces) {
    for (var k = 1; k + 1 < face.vertices.length; k++) {
      final a = face.vertices[0],
          b = face.vertices[k],
          c = face.vertices[k + 1];
      final ab = b - a, ac = c - a;
      if (ab.cross(ac).dot(eye - a) <= 1e-10) continue;
      final h = ray.cross(ac), det = ab.dot(h);
      if (det.abs() < 1e-12) continue;
      final inverse = 1 / det, s = eye - a;
      final u = inverse * s.dot(h);
      if (u < -1e-10 || u > 1 + 1e-10) continue;
      final q = s.cross(ab), v = inverse * ray.dot(q);
      if (v < -1e-10 || u + v > 1 + 1e-10) continue;
      final distance = inverse * ac.dot(q);
      if (distance > 1e-10 &&
          distance < 1 - 1e-10 &&
          !hits.any((t) => (t - distance).abs() < 1e-10)) {
        hits.add(distance);
      }
    }
  }
  return hits.length;
}

double _planarityResidual(Face3 f) {
  var worst = 0.0;
  for (final p in f.vertices) {
    worst = math.max(worst, f.normal.dot(p - f.vertices.first).abs());
  }
  return worst;
}

class _BoundaryEdge {
  final V3 a, b;
  final List<Face3> adjacent;
  _BoundaryEdge(this.a, this.b, Face3 face) : adjacent = [face];
}

bool _same(V3 a, V3 b) => a.x == b.x && a.y == b.y && a.z == b.z;

List<_BoundaryEdge> _materialEdges(List<Face3> faces) {
  final edges = <_BoundaryEdge>[];
  for (final face in faces) {
    for (var k = 0; k < face.vertices.length; k++) {
      final a = face.vertices[k],
          b = face.vertices[(k + 1) % face.vertices.length];
      final found = edges
          .where(
            (e) =>
                (_same(e.a, a) && _same(e.b, b)) ||
                (_same(e.a, b) && _same(e.b, a)),
          )
          .firstOrNull;
      if (found == null) {
        edges.add(_BoundaryEdge(a, b, face));
      } else {
        found.adjacent.add(face);
      }
    }
  }
  // Triangulation diagonals between coplanar faces are not material creases.
  return edges
      .where(
        (e) =>
            e.adjacent.length != 2 ||
            (e.adjacent[0].normal - e.adjacent[1].normal).length > 1e-12,
      )
      .toList();
}

List<Face3> _currentIsland() => World().faces
    .where((f) => f.tag == 'terrain' || f.tag == 'island')
    .toList();
V3 _eye(double yaw) => V3(
  math.sin(yaw) * 29 * math.cos(-.35),
  1 + 29 * math.sin(-.35),
  math.cos(yaw) * 29 * math.cos(-.35),
);
int _countAt(List<QiSpan> spans, double t) =>
    spans.firstWhere((s) => t > s.start - 1e-12 && t < s.end + 1e-12).count;

// Real edge that vanished sixteen times during the original below-island
// 0.1-degree camera orbit. These are geometry coordinates, not screenshot pixels.
const _failureA = V3(9.998120451468184, -.24, 3.4172936558944706);
const _failureB = V3(8.481467369342402, -.24, 6.444248493490652);

void main() {
  test(
    'five-face concave vertex transfers the existing count without double correction',
    () {
      final faces = legacyIslandFixture();
      const vertex = V3(-9.86803681144212, -2.4, .22250000000000103);
      const incoming = V3(-11.087681810609125, -.24, .25000000000000117);
      const outgoing = V3(-9.873012101805354, -.24, 3.377660718472888);
      final eye = _eye(math.pi / 45);
      final local = faces
          .where((f) => f.vertices.any((p) => _same(p, vertex)))
          .toList();
      expect(local.length, 5);
      // This finite-scale independent check establishes both one-sided limits:
      // one other incident facet occludes both directions, so the change is zero.
      for (final epsilon in [1e-3, 1e-4, 1e-5, 1e-6]) {
        final before = vertex + (incoming - vertex).normalized * epsilon;
        final after = vertex + (outgoing - vertex).normalized * epsilon;
        expect(_directRayCount(eye, before, local), 1);
        expect(_directRayCount(eye, after, local), 1);
      }
      final engine = QuantitativeVisibility(faces, eye);
      expect(engine.trace(incoming, vertex).spans.last.count, 1);
      final continuation = engine.trace(vertex, outgoing);
      expect(continuation.reusedEndpoint, isTrue);
      expect(continuation.endpointCorrection, 0);
      expect(continuation.spans.map((s) => s.count), everyElement(1));
      final reverse = QuantitativeVisibility(faces.reversed.toList(), eye);
      expect(reverse.trace(outgoing, vertex).spans.last.count, 1);
      final returnTrace = reverse.trace(vertex, incoming);
      expect(returnTrace.reusedEndpoint, isTrue);
      expect(returnTrace.endpointCorrection, 0);
      expect(returnTrace.spans.first.count, 1);
    },
  );

  test('all source world polygons satisfy the planar-face precondition', () {
    final frames = [0.0, .173, .75, 2.4];
    for (final time in frames) {
      final world = World()..time = time;
      for (final face in world.faces) {
        expect(
          _planarityResidual(face),
          lessThan(1e-10),
          reason: 'time $time tag ${face.tag}; a warped quad has no plane',
        );
      }
    }
  });

  for (final entry in {
    'legacy island': legacyIslandFixture,
    'current island': _currentIsland,
  }.entries) {
    test(
      'paper contour path matches ${entry.key} material edges over a full orbit',
      () {
        final faces = entry.value();
        final edges = _materialEdges(faces);
        expect(faces, isNotEmpty);
        expect(edges, isNotEmpty);
        if (entry.key == 'legacy island') {
          expect(faces.length, greaterThan(50));
          expect(edges.length, greaterThan(50));
        }
        var comparisons = 0;
        final exercisedEdges = <int>{};
        for (var frame = 0; frame < 180; frame++) {
          final eye = _eye(frame * math.pi / 90);
          final visibility = QuantitativeVisibility(faces, eye);
          for (var ei = 0; ei < edges.length; ei++) {
            final edge = edges[ei];
            if (!edge.adjacent.any((f) => f.normal.dot(eye - edge.a) > 1e-9)) {
              continue;
            }
            exercisedEdges.add(ei);
            final trace = visibility.trace(edge.a, edge.b);
            for (final t in [.25, .5, .75]) {
              final point = edge.a + (edge.b - edge.a) * t;
              expect(
                _countAt(trace.spans, t),
                _directRayCount(eye, point, faces),
                reason: 'frame $frame edge $ei t=$t',
              );
              comparisons++;
            }
          }
        }
        // Every outward surface edge must be exercised during the full orbit.
        // Coverage scales with the actual mesh, not the retired cliff complexity.
        expect(exercisedEdges, hasLength(edges.length));
        expect(comparisons, greaterThanOrEqualTo(edges.length * 180));
        if (entry.key == 'legacy island') {
          expect(comparisons, greaterThan(20000));
        }
      },
    );
  }

  test(
    'the formerly flickering edge has no false transitions over 3600 camera frames',
    () {
      final faces = legacyIslandFixture();
      expect(
        _materialEdges(faces).any(
          (e) =>
              (_same(e.a, _failureA) && _same(e.b, _failureB)) ||
              (_same(e.b, _failureA) && _same(e.a, _failureB)),
        ),
        isTrue,
      );
      int? previousActual, previousExpected;
      for (var frame = 0; frame < 3600; frame++) {
        final eye = _eye(frame * math.pi / 1800);
        final trace = QuantitativeVisibility(
          faces,
          eye,
        ).trace(_failureA, _failureB);
        final actual = _countAt(trace.spans, .5);
        final expected = _directRayCount(
          eye,
          (_failureA + _failureB) * .5,
          faces,
        );
        expect(
          actual,
          expected,
          reason: 'frame $frame, yaw=${frame * .1} degrees',
        );
        if (previousExpected == expected) {
          expect(
            actual == 0,
            previousActual == 0,
            reason: 'false visibility transition at frame $frame',
          );
        }
        previousActual = actual;
        previousExpected = expected;
      }
    },
  );

  test(
    'sub-frame camera perturbations cannot revive the old false occlusion',
    () {
      final faces = legacyIslandFixture();
      final bases = [
        0.003490658503988659,
        0.09599310885968813,
        0.11693705988362008,
        0.7958701389094142,
        0.8063421144213803,
        1.0262536001726659,
        1.0454522219446034,
        1.2479104151759457,
        1.2601277199399057,
        1.8116517635701141,
        1.8308503853420517,
        1.9076448724298023,
        1.9163715186897738,
        1.99142067652553,
        2.0018926520374962,
        6.27271333166762,
      ];
      for (final base in bases) {
        for (final delta in [-1e-6, -1e-9, -1e-12, 0.0, 1e-12, 1e-9, 1e-6]) {
          final eye = _eye(base + delta);
          final expected = _directRayCount(
            eye,
            (_failureA + _failureB) * .5,
            faces,
          );
          expect(
            expected,
            0,
            reason: 'control point must remain physically visible',
          );
          final trace = QuantitativeVisibility(
            faces,
            eye,
          ).trace(_failureA, _failureB);
          expect(
            _countAt(trace.spans, .5),
            0,
            reason: 'old transition $base with perturbation $delta',
          );
        }
      }
    },
  );

  for (final entry in {
    'legacy island': legacyIslandFixture,
    'current island': _currentIsland,
  }.entries) {
    test(
      '${entry.key} QI is invariant to face order edge order and edge reversal',
      () {
        final faces = entry.value();
        final edges = _materialEdges(faces);
        for (var frame = 0; frame < 12; frame++) {
          final eye = _eye((frame + .371) * math.pi / 6);
          final shuffled = List<Face3>.of(faces)
            ..shuffle(math.Random(frame + 1967));
          final ordered = QuantitativeVisibility(faces, eye);
          final reordered = QuantitativeVisibility(shuffled, eye);
          final reverse = QuantitativeVisibility(faces.reversed.toList(), eye);
          final expected = <_BoundaryEdge, int>{};
          for (final edge in edges) {
            final truth = _directRayCount(eye, (edge.a + edge.b) * .5, faces);
            expected[edge] = truth;
            final trace = ordered.trace(edge.a, edge.b);
            expect(
              _countAt(trace.spans, .5),
              truth,
              reason:
                  'frame $frame edge ${edges.indexOf(edge)} a=${[edge.a.x, edge.a.y, edge.a.z]} b=${[edge.b.x, edge.b.y, edge.b.z]} reused=${trace.reusedEndpoint} correction=${trace.endpointCorrection} seed=${trace.seed}',
            );
          }
          final shuffledEdges = List<_BoundaryEdge>.of(edges)
            ..shuffle(math.Random(frame + 806007));
          for (final edge in shuffledEdges) {
            expect(
              _countAt(reordered.trace(edge.a, edge.b).spans, .5),
              expected[edge],
            );
          }
          for (final edge in edges.reversed) {
            expect(
              _countAt(reverse.trace(edge.b, edge.a).spans, .5),
              expected[edge],
            );
          }
        }
      },
    );
  }

  test(
    'the visible-only Canvas pipeline actually emits the formerly missing rim',
    () async {
      const area = Rect.fromLTWH(0, 0, 800, 600);
      final faces = legacyIslandFixture();
      for (final yaw in [
        0.0017453292519943296,
        0.003490658503988659,
        0.09424777960769379,
        0.09599310885968813,
      ]) {
        final camera = Camera3(_eye(yaw), const V3(0, 1, 0), focal: 700);
        final point = camera.project((_failureA + _failureB) * .5, area)!;
        expect(
          _directRayCount(camera.position, (_failureA + _failureB) * .5, faces),
          0,
        );
        final recorder = PictureRecorder();
        CanvasRenderer().draw(
          Canvas(recorder),
          area,
          faces,
          camera,
          RenderMode.hiddenLine,
        );
        final picture = recorder.endRecording();
        final image = await picture.toImage(800, 600);
        final pixels = await image.toByteData(format: ImageByteFormat.rawRgba);
        var ink = false;
        for (var y = point.dy.floor() - 2; y <= point.dy.ceil() + 2; y++) {
          for (var x = point.dx.floor() - 2; x <= point.dx.ceil() + 2; x++) {
            if (x < 0 || y < 0 || x >= 800 || y >= 600) continue;
            final i = (y * 800 + x) * 4;
            ink |=
                pixels!.getUint8(i + 1) > 190 && pixels.getUint8(i + 3) > 100;
          }
        }
        image.dispose();
        picture.dispose();
        expect(ink, isTrue, reason: 'visible-only dropped the rim at yaw $yaw');
      }
    },
  );
}
