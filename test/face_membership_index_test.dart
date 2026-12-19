import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:invisible_world/geometry.dart';
import 'package:invisible_world/material_geometry.dart';
import 'package:invisible_world/paper_membership.dart';
import 'package:invisible_world/world.dart';

void _expectOrder(List<Face3> candidates, List<Face3> source) {
  final selected = candidates.toSet();
  expect(candidates, [
    for (final face in source)
      if (selected.contains(face)) face,
  ]);
}

void main() {
  test('ray candidates include every independently classified world hit', () {
    final faces = World().faces, index = FaceMembershipIndex(faces);
    final targets = <V3>[];
    for (var i = 0; i < faces.length; i += 7) {
      final f = faces[i];
      targets.add(f.vertices.first);
      targets.add((f.vertices.first + f.vertices[1]) * .5);
    }
    var hits = 0, queries = 0;
    for (final eye in [
      const V3(15, 13, 22),
      const V3(0, -9, 28),
      const V3(-19, 4, -21),
    ]) {
      for (final target in targets) {
        final ray = target - eye,
            candidates = index.candidatesAlongRay(eye, ray),
            selected = candidates.toSet();
        _expectOrder(candidates, faces);
        for (final f in faces) {
          final n = f.normal, denominator = n.dot(ray);
          if (denominator == 0) continue;
          final t = n.dot(f.vertices.first - eye) / denominator;
          if (t <= 0 || t >= 1) continue;
          final hit = eye + ray * t;
          if (locateInFace(hit, f) != BoundaryLocation.outside) {
            expect(
              selected.contains(f),
              isTrue,
              reason: 'ray $queries omitted a measured hit',
            );
            hits++;
          }
        }
        queries++;
      }
    }
    expect(targets, isNotEmpty);
    expect(queries, targets.length * 3);
    expect(hits, greaterThan(1000));
  });

  test('point candidates include every measured incident or contact face', () {
    final faces = World().faces, index = FaceMembershipIndex(faces);
    var contacts = 0;
    for (var i = 0; i < faces.length; i += 3) {
      final vertex = faces[i].vertices.first,
          candidates = index.candidatesAtPoint(vertex),
          selected = candidates.toSet();
      _expectOrder(candidates, faces);
      for (final f in faces) {
        if (f.normal.dot(vertex - f.vertices.first).abs() <= faceRoundoff(f) &&
            locateInFace(vertex, f) != BoundaryLocation.outside) {
          expect(selected.contains(f), isTrue);
          contacts++;
        }
      }
    }
    expect(contacts, greaterThan(500));
  });

  test(
    'candidate ordering survives mixed axes duplicates and caller list changes',
    () {
      final faces = <Face3>[];
      for (var axis = 0; axis < 3; axis++) {
        for (var i = 0; i < 16; i++) {
          V3 p(double x, double y) => switch (axis) {
            0 => V3(i.toDouble(), x, y),
            1 => V3(x, i.toDouble(), y),
            _ => V3(x, y, i.toDouble()),
          };
          faces.add(
            Face3([
              p(-1, -1),
              p(1, -1),
              p(1, 1),
              p(-1, 1),
            ], const Color(0xffffffff)),
          );
        }
      }
      faces.shuffle(math.Random(1967));
      faces.addAll([faces.first, faces[15]]);
      final snapshot = [...faces], index = FaceMembershipIndex(faces);
      faces.clear();
      _expectOrder(index.candidatesAtPoint(const V3(0, 0, 0)), snapshot);
      _expectOrder(
        index.candidatesAlongRay(const V3(-20, -20, -20), const V3(40, 40, 40)),
        snapshot,
      );
      expect(
        index.candidatesAlongRay(const V3(-20, -20, -20), const V3(40, 40, 40)),
        snapshot,
      );
    },
  );

  test(
    'ray broad phase uses the computed end and retains boundary contacts',
    () {
      final face = Face3(const [
        V3(-.5, -1, 0),
        V3(.5, -1, 0),
        V3(.5, 1, 0),
        V3(-.5, 1, 0),
      ], const Color(0xffffffff));
      final index = FaceMembershipIndex([face]);
      const eye = V3(1e16, 0, 1), target = V3(1, 0, 0);
      final ray = target - eye, end = eye + ray;
      expect(
        end.x,
        0,
      ); // target.x was 1, but eye + ray is the evaluation endpoint.
      expect(index.candidatesAlongRay(eye, ray), [face]);
      expect(index.candidatesAtPoint(const V3(.5, 1, 0)), [face]);
      expect(index.candidatesAtPoint(const V3(.5 + 1e-14, 1, 0)), isEmpty);
    },
  );

  test(
    'nonfinite arithmetic falls back to all faces and empty input stays empty',
    () {
      final face = Face3(const [
        V3(0, 0, 0),
        V3(1, 0, 0),
        V3(0, 1, 0),
      ], const Color(0xffffffff));
      final index = FaceMembershipIndex([face]);
      for (final query in [
        (const V3(double.nan, 0, 0), const V3(1, 0, 0)),
        (const V3(0, 0, 0), const V3(double.infinity, 0, 0)),
        (const V3(1e308, 0, 0), const V3(1e308, 0, 0)),
      ]) {
        expect(index.candidatesAlongRay(query.$1, query.$2), [face]);
      }
      expect(index.candidatesAtPoint(const V3(double.nan, 0, 0)), [face]);
      final empty = FaceMembershipIndex([]);
      expect(empty.candidatesAtPoint(const V3(0, 0, 0)), isEmpty);
      expect(
        empty.candidatesAlongRay(const V3(0, 0, 0), const V3(1, 1, 1)),
        isEmpty,
      );
    },
  );

  test('candidate lookup does not fill holes or replace exact membership', () {
    final face = Face3(
      const [V3(-2, -2, 0), V3(2, -2, 0), V3(2, 2, 0), V3(-2, 2, 0)],
      const Color(0xffffffff),
      holes: const [
        [V3(-1, -1, 0), V3(-1, 1, 0), V3(1, 1, 0), V3(1, -1, 0)],
      ],
    );
    final index = FaceMembershipIndex([face]);
    expect(index.candidatesAtPoint(const V3(0, 0, 0)), [face]);
    expect(locateInFace(const V3(0, 0, 0), face), BoundaryLocation.outside);
    expect(index.candidatesAlongRay(const V3(0, 0, -1), const V3(0, 0, 2)), [
      face,
    ]);
  });
}
