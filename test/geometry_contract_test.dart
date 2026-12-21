import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:invisible_world/geometry.dart';
import 'package:invisible_world/material_geometry.dart';
import 'package:invisible_world/world.dart';

String pointKey(V3 p) =>
    '${(p.x * 1e8).round()},${(p.y * 1e8).round()},${(p.z * 1e8).round()}';
String edgeKey(V3 a, V3 b) {
  final aa = pointKey(a), bb = pointKey(b);
  return aa.compareTo(bb) < 0 ? '$aa/$bb' : '$bb/$aa';
}

double planeError(Face3 f) => f.vertices
    .map((v) => f.normal.dot(v - f.vertices.first).abs())
    .reduce(math.max);

bool convex(Face3 f) {
  final n = f.normal;
  for (var i = 0; i < f.vertices.length; i++) {
    final a = f.vertices[i], b = f.vertices[(i + 1) % f.vertices.length];
    for (final p in f.vertices) {
      if ((b - a).cross(p - a).dot(n) < -1e-8) return false;
    }
  }
  return true;
}

Map<String, List<(V3, V3, int)>> topology(List<Face3> faces) {
  final result = <String, List<(V3, V3, int)>>{};
  for (var fi = 0; fi < faces.length; fi++) {
    final f = faces[fi];
    for (var i = 0; i < f.vertices.length; i++) {
      final a = f.vertices[i], b = f.vertices[(i + 1) % f.vertices.length];
      result.putIfAbsent(edgeKey(a, b), () => []).add((a, b, fi));
    }
  }
  return result;
}

bool properPiercing(V3 a, V3 b, Face3 f) {
  final n = f.normal;
  final da = n.dot(a - f.vertices.first), db = n.dot(b - f.vertices.first);
  if (da * db >= -1e-12 || da.abs() < 1e-7 || db.abs() < 1e-7) return false;
  final t = da / (da - db);
  if (t <= 1e-7 || t >= 1 - 1e-7) return false;
  final p = a + (b - a) * t;
  for (var i = 0; i < f.vertices.length; i++) {
    final v = f.vertices[i], w = f.vertices[(i + 1) % f.vertices.length];
    if ((w - v).cross(p - v).dot(n) <= 1e-8) return false;
  }
  return true;
}

int _orientationErrors(Iterable<List<(V3, V3, int)>> edges) {
  var errors = 0;
  for (final incident in edges) {
    if (incident.length == 2 &&
        pointKey(incident[0].$1) == pointKey(incident[1].$1)) {
      errors++;
    }
  }
  return errors;
}

class _IntersectionAudit {
  int piercings = 0, piercedEdges = 0;
  int materialPiercings = 0, piercedMaterialEdges = 0;
  final examples = <Map<String, Object>>[];
  final materialExamples = <Map<String, Object>>[];

  void recordPiercing(
    int edgeFace,
    int piercedFace,
    V3 a,
    V3 b, {
    required bool material,
  }) {
    piercings++;
    if (material) materialPiercings++;
    Map<String, Object> example() => {
      'edgeFace': edgeFace,
      'piercedFace': piercedFace,
      'a': [a.x, a.y, a.z],
      'b': [b.x, b.y, b.z],
    };
    if (examples.length < 5) examples.add(example());
    if (material && materialExamples.length < 5) {
      materialExamples.add(example());
    }
  }

  void recordPiercedEdge({required bool material}) {
    piercedEdges++;
    if (material) piercedMaterialEdges++;
  }

  Map<String, Object> toMap() => {
    'properPiercings': piercings,
    'piercedEdges': piercedEdges,
    'piercingExamples': examples,
    'properMaterialPiercings': materialPiercings,
    'piercedMaterialEdges': piercedMaterialEdges,
    'materialPiercingExamples': materialExamples,
  };
}

Map<String, Object> _auditIntersections(
  List<Face3> faces,
  Iterable<List<(V3, V3, int)>> edges,
  List<int> invalidPlane,
) {
  final audit = _IntersectionAudit();
  for (final incident in edges) {
    final (a, b, _) = incident.first;
    final material =
        !(incident.length == 2 &&
            (faces[incident[0].$3].normal - faces[incident[1].$3].normal)
                    .length <
                1e-8);
    var hit = false;
    for (var i = 0; i < faces.length; i++) {
      final f = faces[i];
      if (invalidPlane.contains(i) || incident.any((e) => e.$3 == i)) {
        continue;
      }
      if (properPiercing(a, b, f)) {
        audit.recordPiercing(incident.first.$3, i, a, b, material: material);
        hit = true;
      }
    }
    if (hit) audit.recordPiercedEdge(material: material);
  }
  return audit.toMap();
}

Map<String, Object> auditGeometry(
  List<Face3> faces, {
  bool intersections = false,
}) {
  final edges = topology(faces);
  final invalidPlane = [
    for (var i = 0; i < faces.length; i++)
      if (planeError(faces[i]) > 1e-8) i,
  ];
  final nonconvex = [
    for (var i = 0; i < faces.length; i++)
      if (!convex(faces[i])) i,
  ];
  final orientationErrors = _orientationErrors(edges.values);
  final intersectionAudit = intersections
      ? _auditIntersections(faces, edges.values, invalidPlane)
      : const <String, Object>{};
  return {
    'faces': faces.length,
    'edges': edges.length,
    'nonplanarFaces': invalidPlane,
    'maxPlaneError': faces.map(planeError).reduce(math.max),
    'nonconvexFaces': nonconvex,
    'degenerateFaces': faces.where((f) => f.normal.length < .5).length,
    'boundaryEdges': edges.values.where((e) => e.length == 1).length,
    'nonManifoldEdges': edges.values.where((e) => e.length > 2).length,
    'orientationErrors': orientationErrors,
    ...intersectionAudit,
  };
}

void main() {
  test(
    'rendered faces stay planar and the scene satisfies material assumptions',
    () {
      final world = World();
      for (final t in [0.0, 0.013, 0.25, 1.3, 5.7]) {
        world.time = t;
        world.facing = t * 0.7;
        final faces = world.faces;
        expect(auditMaterialGeometry(faces).issues, isEmpty, reason: 'time $t');
        for (var i = 0; i < faces.length; i++) {
          final f = faces[i];
          expect(
            f.normal.length,
            closeTo(1, 1e-9),
            reason: 'degenerate face $i at time $t',
          );
          expect(
            planeError(f),
            lessThan(1e-8),
            reason: 'nonplanar face $i at time $t',
          );
        }
      }
    },
  );

  test('island is one closed consistently wound genus-zero surface', () {
    final faces = World().faces
        .where((f) => f.tag == 'terrain' || f.tag == 'island')
        .toList();
    final edges = topology(faces);
    expect(
      faces.length,
      lessThanOrEqualTo(24),
      reason: 'The simple disc should not regain the retired cliff facets',
    );
    for (final incident in edges.values) {
      expect(
        incident,
        hasLength(2),
        reason: 'crack, T-junction, or nonmanifold edge',
      );
      expect(
        pointKey(incident[0].$1),
        pointKey(incident[1].$2),
        reason: 'inconsistent edge orientation',
      );
      expect(
        pointKey(incident[0].$2),
        pointKey(incident[1].$1),
        reason: 'inconsistent edge orientation',
      );
    }
    final vertices = faces.expand((f) => f.vertices).map(pointKey).toSet();
    expect(vertices.length - edges.length + faces.length, 2);
    final reached = <int>{0};
    var changed = true;
    while (changed) {
      changed = false;
      for (final incident in edges.values) {
        if (incident.any((e) => reached.contains(e.$3))) {
          for (final e in incident) {
            changed = reached.add(e.$3) || changed;
          }
        }
      }
    }
    expect(reached, hasLength(faces.length));
    var volume = 0.0;
    for (final f in faces) {
      for (var i = 1; i < f.vertices.length - 1; i++) {
        volume +=
            f.vertices.first.dot(f.vertices[i].cross(f.vertices[i + 1])) / 6;
      }
    }
    expect(
      volume,
      greaterThan(0),
      reason: 'closed surface must be outward wound',
    );
  });

  test('island is a constant-thickness disc with unsplit planar caps', () {
    final faces = World().faces
        .where((f) => f.tag == 'terrain' || f.tag == 'island')
        .toList();
    final top = faces.singleWhere((f) => f.normal.y > .999999);
    final bottom = faces.singleWhere((f) => f.normal.y < -.999999);
    expect(top.vertices.length, greaterThanOrEqualTo(12));
    expect(bottom.vertices.length, top.vertices.length);
    expect(top.vertices.every((p) => p.y == 0), isTrue);
    final bottomY = bottom.vertices.first.y;
    expect(bottomY, lessThan(0));
    expect(bottom.vertices.every((p) => p.y == bottomY), isTrue);
    final topRing = top.vertices.map((p) => (p.x, p.z)).toSet();
    final bottomRing = bottom.vertices.map((p) => (p.x, p.z)).toSet();
    expect(
      bottomRing,
      topRing,
      reason: 'Vertical sides keep constant thickness',
    );
    final cx =
        top.vertices.fold<double>(0, (v, p) => v + p.x) / top.vertices.length;
    final cz =
        top.vertices.fold<double>(0, (v, p) => v + p.z) / top.vertices.length;
    final radius = math.sqrt(
      math.pow(top.vertices.first.x - cx, 2) +
          math.pow(top.vertices.first.z - cz, 2),
    );
    for (final p in top.vertices) {
      final distance = math.sqrt(math.pow(p.x - cx, 2) + math.pow(p.z - cz, 2));
      expect(
        distance,
        closeTo(radius, 1e-8),
        reason: 'The perimeter is circular rather than an irregular cliff',
      );
    }
    final walls = faces.where(
      (f) => !identical(f, top) && !identical(f, bottom),
    );
    expect(walls.length, top.vertices.length);
    for (final wall in walls) {
      expect(wall.vertices, hasLength(4));
      expect(wall.vertices.every((p) => p.y == 0 || p.y == bottomY), isTrue);
    }
  });

  test('no island material edge pierces another island face interior', () {
    final faces = World().faces
        .where((f) => f.tag == 'terrain' || f.tag == 'island')
        .toList();
    final edges = topology(faces);
    for (final incident in edges.values) {
      final (a, b, _) = incident.first;
      for (var i = 0; i < faces.length; i++) {
        if (incident.any((e) => e.$3 == i)) continue;
        expect(
          properPiercing(a, b, faces[i]),
          isFalse,
          reason: 'edge on face ${incident.first.$3} pierces face $i',
        );
      }
    }
  });

  test('auditable geometry inventory', () {
    final faces = World().faces;
    debugPrint(
      'WORLD ${jsonEncode(auditGeometry(faces, intersections: true))}',
    );
    final island = faces
        .where((f) => f.tag == 'terrain' || f.tag == 'island')
        .toList();
    debugPrint(
      'ISLAND ${jsonEncode(auditGeometry(island, intersections: true))}',
    );
    expect(island, isNotEmpty);
  });
}
