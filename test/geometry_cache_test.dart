import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:invisible_world/geometry.dart';
import 'package:invisible_world/material_geometry.dart';
import 'package:invisible_world/paper_membership.dart';

const _white = Color(0xffffffff);

void main() {
  test(
    'cached geometry owns outer and hole boundaries independently of inputs',
    () {
      final outer = [
        const V3(0, 0, 0),
        const V3(4, 0, 0),
        const V3(4, 4, 0),
        const V3(0, 4, 0),
      ];
      final hole = [
        const V3(1, 1, 0),
        const V3(1, 3, 0),
        const V3(3, 3, 0),
        const V3(3, 1, 0),
      ];
      final holes = [hole];
      final face = Face3(outer, _white, holes: holes);
      validatePlanarFace(face);
      final roundoff = faceRoundoff(face);
      final normal = face.normal;
      final material = MaterialGeometry([face]);
      expect(locateInFace(const V3(2, 2, 0), face), BoundaryLocation.outside);
      expect(locateInFace(const V3(.5, .5, 0), face), BoundaryLocation.inside);

      // Aliases held by the model builder must not invalidate prepared data.
      outer[0] = const V3(100, 100, 100);
      outer.clear();
      hole[0] = const V3(-100, -100, -100);
      hole.clear();
      holes.clear();
      expect(face.vertices.length, 4);
      expect(face.holes.single.length, 4);
      expect(face.normal, same(normal));
      expect(faceRoundoff(face), roundoff);
      expect(() => validatePlanarFace(face), returnsNormally);
      expect(locateInFace(const V3(2, 2, 0), face), BoundaryLocation.outside);
      expect(locateInFace(const V3(.5, .5, 0), face), BoundaryLocation.inside);
      expect(material.cuts(const V3(.5, .5, -1), const V3(.5, .5, 1)), [
        0,
        .5,
        1,
      ]);
      expect(
        MaterialGeometry([face]).cuts(const V3(2, 2, -1), const V3(2, 2, 1)),
        [0, 1],
      );
    },
  );

  test('published boundary lists reject mutation at every level', () {
    final face = Face3(
      const [V3(0, 0, 0), V3(4, 0, 0), V3(0, 4, 0)],
      _white,
      holes: const [
        [V3(1, 1, 0), V3(1, 2, 0), V3(2, 1, 0)],
      ],
    );
    expect(() => face.vertices.clear(), throwsUnsupportedError);
    expect(() => face.holes.clear(), throwsUnsupportedError);
    expect(
      () => face.holes.single[0] = const V3(0, 0, 1),
      throwsUnsupportedError,
    );
    expect(() => face.boundaries.clear(), throwsUnsupportedError);
    expect(() => face.boundaries.last.clear(), throwsUnsupportedError);
  });

  test('axis-aligned exact signs preserve subnormal and huge boundaries', () {
    for (final scale in [1e-300, 1e300]) {
      for (final reversed in [false, true]) {
        final loop = [
          V3(0, 0, 0),
          V3(scale, 0, 0),
          V3(scale, scale, 0),
          V3(0, scale, 0),
        ];
        final face = Face3(reversed ? loop.reversed.toList() : loop, _white);
        expect(
          locateInFace(V3(scale / 2, scale / 2, 0), face),
          BoundaryLocation.inside,
        );
        expect(
          locateInFace(V3(-scale, scale / 2, 0), face),
          BoundaryLocation.outside,
        );
        expect(
          locateInFace(V3(0, scale / 2, 0), face),
          BoundaryLocation.boundary,
        );
        expect(
          locateInFaceLimit(const V3(0, 0, 0), V3(scale, scale, 0), face),
          BoundaryLocation.inside,
        );
        expect(
          locateInFaceLimit(const V3(0, 0, 0), V3(-scale, scale, 0), face),
          BoundaryLocation.outside,
        );
      }
    }
  });

  test('signed zero remains a geometric equality at projected corners', () {
    final face = Face3(const [
      V3(-0.0, -0.0, 0),
      V3(2, 0, 0),
      V3(2, 2, 0),
      V3(0, 2, 0),
    ], _white);
    for (final x in [0.0, -0.0]) {
      for (final y in [0.0, -0.0]) {
        expect(locateInFace(V3(x, y, 0), face), BoundaryLocation.boundary);
        expect(
          locateInFaceLimit(V3(x, y, 0), V3(x, y, 0), face),
          BoundaryLocation.boundary,
        );
        expect(
          locateInFaceLimit(V3(x, y, 0), const V3(1, 1, 0), face),
          BoundaryLocation.inside,
        );
        expect(
          locateInFaceLimit(V3(x, y, 0), const V3(-1, 1, 0), face),
          BoundaryLocation.outside,
        );
      }
    }
  });

  test(
    'projection bounds preserve exact boundary and one-sided transitions',
    () {
      final face = Face3(
        const [V3(0, 0, 0), V3(4, 0, 0), V3(4, 4, 0), V3(0, 4, 0)],
        _white,
        holes: const [
          [V3(1, 1, 0), V3(1, 3, 0), V3(3, 3, 0), V3(3, 1, 0)],
        ],
      );
      for (final entry in [
        (const V3(0, 2, 0), const V3(1, 0, 0)),
        (const V3(4, 2, 0), const V3(-1, 0, 0)),
        (const V3(2, 0, 0), const V3(0, 1, 0)),
        (const V3(2, 4, 0), const V3(0, -1, 0)),
      ]) {
        final p = entry.$1, inward = entry.$2;
        expect(locateInFace(p, face), BoundaryLocation.boundary);
        expect(locateInFaceLimit(p, inward, face), BoundaryLocation.inside);
        expect(
          locateInFaceLimit(p, inward * -1, face),
          BoundaryLocation.outside,
        );
        expect(
          locateInFaceLimit(p, const V3(0, 0, 0), face),
          BoundaryLocation.boundary,
        );
      }
      expect(locateInFace(const V3(2, 2, 0), face), BoundaryLocation.outside);
      expect(
        locateInFaceLimit(const V3(1, 2, 0), const V3(-1, 0, 0), face),
        BoundaryLocation.inside,
      );
      expect(
        locateInFaceLimit(const V3(1, 2, 0), const V3(1, 0, 0), face),
        BoundaryLocation.outside,
      );
      // Any finite derivative cannot move a strictly outside point into the
      // face in the limit epsilon -> 0+, even when it is extremely large.
      expect(
        locateInFaceLimit(const V3(-1, 2, 0), const V3(1e300, 0, 0), face),
        BoundaryLocation.outside,
      );
    },
  );

  test(
    'projection bounds include all loops without assuming hole placement',
    () {
      // Invalid solid input, but the membership primitive still applies parity
      // to the supplied loops. Its broad phase must not change that result.
      final face = Face3(
        const [V3(0, 0, 0), V3(2, 0, 0), V3(2, 2, 0), V3(0, 2, 0)],
        _white,
        holes: const [
          [V3(3, 3, 0), V3(3, 4, 0), V3(4, 4, 0), V3(4, 3, 0)],
        ],
      );
      expect(
        locateInFace(const V3(3.5, 3.5, 0), face),
        BoundaryLocation.inside,
      );
      expect(
        locateInFaceLimit(const V3(3, 3, 0), const V3(1, 1, 0), face),
        BoundaryLocation.inside,
      );
      expect(
        locateInFace(const V3(4.5, 3.5, 0), face),
        BoundaryLocation.outside,
      );
    },
  );
}
