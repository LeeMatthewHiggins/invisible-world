import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:invisible_world/geometry.dart';
import 'package:invisible_world/paper_membership.dart';
import 'support/exhaustive_membership.dart';

typedef Point = (double, double);

V3 lift(Point point, int axis) => switch (axis) {
  0 => V3(0, point.$1, point.$2),
  1 => V3(point.$1, 0, point.$2),
  _ => V3(point.$1, point.$2, 0),
};

int compareQueries(
  List<List<Point>> loops,
  List<Point> queries, {
  double scale = 1,
  int axis = 2,
}) {
  V3 world(Point p) => lift((p.$1 * scale, p.$2 * scale), axis);
  final face = Face3(
    loops.first.map(world).toList(),
    const Color(0xffffffff),
    holes: [for (final loop in loops.skip(1)) loop.map(world).toList()],
  );
  var checks = 0;
  for (final query in queries) {
    final point = world(query);
    expect(
      locateInFace(point, face),
      exhaustiveLocateInFace(point, face),
      reason: 'query $query, scale $scale, axis $axis',
    );
    checks++;
    for (final direction in const <Point>[
      (0, 0),
      (1, 0),
      (-1, 0),
      (0, 1),
      (0, -1),
      (1, 1),
      (-1, 1),
      (1, -1),
    ]) {
      final d = world(direction);
      expect(
        locateInFaceLimit(point, d, face),
        exhaustiveLocateInFaceLimit(point, d, face),
        reason: 'query $query, direction $direction, scale $scale, axis $axis',
      );
      checks++;
    }
  }
  return checks;
}

void main() {
  test(
    'edge rejection preserves exhaustive parity for concave and holed faces',
    () {
      const loops = <List<Point>>[
        [(0, 0), (8, 0), (8, 8), (6, 8), (6, 5), (4, 5), (4, 8), (0, 8)],
        [(1, 1), (1, 3), (3, 3), (3, 1)],
      ];
      final queries = <Point>[
        for (var y = -2; y <= 18; y++)
          for (var x = -2; x <= 18; x++) (x / 2, y / 2),
      ];
      var checks = 0;
      for (final axis in [0, 1, 2]) {
        for (final reversed in [false, true]) {
          checks += compareQueries(
            [
              for (final loop in loops)
                reversed ? loop.reversed.toList() : loop,
            ],
            queries,
            axis: axis,
          );
        }
      }
      expect(checks, 23814);
    },
  );

  test(
    'candidate rejection retains vertex tangencies and exact fallback at extreme scales',
    () {
      const loops = <List<Point>>[
        [(0, -4), (4, 0), (2, 2), (1, 1), (0, 4), (-4, 0)],
        [(-1, -1), (-1, 0), (0, 0), (0, -1)],
      ];
      final queries = <Point>[
        for (final loop in loops) ...loop,
        for (final loop in loops)
          for (var i = 0; i < loop.length; i++)
            (
              (loop[i].$1 + loop[(i + 1) % loop.length].$1) / 2,
              (loop[i].$2 + loop[(i + 1) % loop.length].$2) / 2,
            ),
        (0, 0),
        (-2, -2),
        (-2, 2),
        (2, 1),
        (2, 3),
        (3, 2),
        (0, 1e-12),
        (0, -1e-12),
        (-1 - 1e-12, 0),
        (-1 + 1e-12, 0),
      ];
      for (final scale in [1e-150, 1.0, 1e200]) {
        for (final axis in [0, 1, 2]) {
          compareQueries(loops, queries, scale: scale, axis: axis);
        }
      }
    },
  );

  test(
    'random polygon and direction queries match the exhaustive implementation',
    () {
      final random = math.Random(1967);
      for (var shape = 0; shape < 80; shape++) {
        final count = 4 + random.nextInt(8);
        final ring = <Point>[];
        for (var i = 0; i < count; i++) {
          final angle = 2 * math.pi * i / count;
          final radius = 1 + random.nextDouble() * 5;
          ring.add((math.cos(angle) * radius, math.sin(angle) * radius));
        }
        final queries = <Point>[
          ...ring,
          for (var i = 0; i < 30; i++)
            (random.nextDouble() * 14 - 7, random.nextDouble() * 14 - 7),
        ];
        compareQueries([ring], queries, axis: shape % 3);
      }
    },
  );
}
