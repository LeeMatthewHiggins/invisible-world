import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:invisible_world/geometry.dart';
import 'package:invisible_world/paper_membership.dart';

const color = Color(0xffffffff);
Face3 polygon(
  List<(double, double)> points, {
  List<List<V3>> holes = const [],
}) => Face3([for (final p in points) V3(p.$1, p.$2, 0)], color, holes: holes);

void main() {
  test(
    'symbolic convex vertex limits distinguish entry, exit, and boundary',
    () {
      final face = polygon([(0, 0), (2, 0), (2, 2), (0, 2)]);
      const vertex = V3(0, 0, 0);
      expect(
        locateInFaceLimit(vertex, const V3(1, 1, 0), face),
        BoundaryLocation.inside,
      );
      expect(
        locateInFaceLimit(vertex, const V3(-1, 1, 0), face),
        BoundaryLocation.outside,
      );
      expect(
        locateInFaceLimit(vertex, const V3(1, -1, 0), face),
        BoundaryLocation.outside,
      );
      expect(
        locateInFaceLimit(vertex, const V3(1, 0, 0), face),
        BoundaryLocation.boundary,
      );
      expect(
        locateInFaceLimit(vertex, const V3(-1, 0, 0), face),
        BoundaryLocation.outside,
      );
      expect(
        locateInFaceLimit(vertex, const V3(0, 0, 0), face),
        BoundaryLocation.boundary,
      );
    },
  );
  test('symbolic concave corner limits preserve both material legs', () {
    final face = polygon([(0, 0), (2, 0), (2, 1), (1, 1), (1, 2), (0, 2)]);
    const corner = V3(1, 1, 0);
    expect(
      locateInFaceLimit(corner, const V3(-1, 1, 0), face),
      BoundaryLocation.inside,
    );
    expect(
      locateInFaceLimit(corner, const V3(1, -1, 0), face),
      BoundaryLocation.inside,
    );
    expect(
      locateInFaceLimit(corner, const V3(-1, -1, 0), face),
      BoundaryLocation.inside,
    );
    expect(
      locateInFaceLimit(corner, const V3(1, 1, 0), face),
      BoundaryLocation.outside,
    );
    expect(
      locateInFaceLimit(corner, const V3(1, 0, 0), face),
      BoundaryLocation.boundary,
    );
    expect(
      locateInFaceLimit(corner, const V3(-1, 0, 0), face),
      BoundaryLocation.inside,
    );
  });
  test('symbolic limits at a hole wall and corner honor the hole', () {
    final face = polygon(
      [(0, 0), (4, 0), (4, 4), (0, 4)],
      holes: [
        [
          const V3(1, 1, 0),
          const V3(1, 3, 0),
          const V3(3, 3, 0),
          const V3(3, 1, 0),
        ],
      ],
    );
    expect(
      locateInFaceLimit(const V3(1, 2, 0), const V3(1, 0, 0), face),
      BoundaryLocation.outside,
    );
    expect(
      locateInFaceLimit(const V3(1, 2, 0), const V3(-1, 0, 0), face),
      BoundaryLocation.inside,
    );
    expect(
      locateInFaceLimit(const V3(1, 2, 0), const V3(0, 1, 0), face),
      BoundaryLocation.boundary,
    );
    expect(
      locateInFaceLimit(const V3(1, 1, 0), const V3(1, 1, 0), face),
      BoundaryLocation.outside,
    );
    expect(
      locateInFaceLimit(const V3(1, 1, 0), const V3(-1, 1, 0), face),
      BoundaryLocation.inside,
    );
  });
  test(
    'symbolic limit has no finite sampling distance or coordinate epsilon',
    () {
      final face = polygon([
        (0, 0),
        (1e-150, 0),
        (1e-150, 1e-150),
        (0, 1e-150),
      ]);
      expect(
        locateInFaceLimit(const V3(0, 0, 0), const V3(1e150, 1e150, 0), face),
        BoundaryLocation.inside,
      );
      expect(
        locateInFaceLimit(
          const V3(0, 0, 0),
          const V3(-1e-200, 1e-200, 0),
          face,
        ),
        BoundaryLocation.outside,
      );
    },
  );
  test('symbolic limits project onto vertical face planes', () {
    final face = Face3(const [
      V3(2, 0, 0),
      V3(2, 2, 0),
      V3(2, 2, 2),
      V3(2, 0, 2),
    ], color);
    expect(
      locateInFaceLimit(const V3(2, 0, 0), const V3(0, 1, 1), face),
      BoundaryLocation.inside,
    );
    expect(
      locateInFaceLimit(const V3(2, 0, 0), const V3(0, -1, 1), face),
      BoundaryLocation.outside,
    );
  });
  test(
    'Rutledge parity accepts both legs of a concave L and rejects its notch',
    () {
      final face = polygon([(0, 0), (2, 0), (2, 1), (1, 1), (1, 2), (0, 2)]);
      expect(locateInFace(const V3(.5, 1.5, 0), face), BoundaryLocation.inside);
      expect(locateInFace(const V3(1.5, .5, 0), face), BoundaryLocation.inside);
      expect(
        locateInFace(const V3(1.5, 1.5, 0), face),
        BoundaryLocation.outside,
      );
      expect(
        locateInFace(const V3(-.5, .5, 0), face),
        BoundaryLocation.outside,
      );
    },
  );
  test('internal boundaries remove holes without filling their interiors', () {
    final face = polygon(
      [(0, 0), (4, 0), (4, 4), (0, 4)],
      holes: [
        [
          const V3(1, 1, 0),
          const V3(1, 3, 0),
          const V3(3, 3, 0),
          const V3(3, 1, 0),
        ],
      ],
    );
    expect(locateInFace(const V3(.5, 2, 0), face), BoundaryLocation.inside);
    expect(locateInFace(const V3(2, 2, 0), face), BoundaryLocation.outside);
    expect(locateInFace(const V3(1, 2, 0), face), BoundaryLocation.boundary);
    expect(locateInFace(const V3(1, 1, 0), face), BoundaryLocation.boundary);
    expect(locateInFace(const V3(0, 2, 0), face), BoundaryLocation.boundary);
  });
  test('ray through vertices counts crossings once and handles tangencies', () {
    final diamond = polygon([(0, 1), (1, 0), (2, 1), (1, 2)]);
    expect(locateInFace(const V3(1, 1, 0), diamond), BoundaryLocation.inside);
    expect(locateInFace(const V3(-1, 1, 0), diamond), BoundaryLocation.outside);
    expect(locateInFace(const V3(-1, 2, 0), diamond), BoundaryLocation.outside);
    expect(locateInFace(const V3(1, 2, 0), diamond), BoundaryLocation.boundary);
    expect(
      locateInFace(const V3(.5, 1.5, 0), diamond),
      BoundaryLocation.boundary,
    );
  });
  test('membership does not depend on winding or dominant projection axis', () {
    const points = [V3(2, 0, 0), V3(2, 2, 0), V3(2, 2, 2), V3(2, 0, 2)];
    for (final loop in [points, points.reversed.toList()]) {
      final face = Face3(loop, color);
      expect(locateInFace(const V3(2, 1, 1), face), BoundaryLocation.inside);
      expect(locateInFace(const V3(2, 3, 1), face), BoundaryLocation.outside);
    }
  });
  test(
    'collinear initial vertices do not invalidate a valid planar boundary',
    () {
      final face = polygon([(0, 0), (1, 0), (2, 0), (2, 2), (0, 2)]);
      expect(locateInFace(const V3(1, 1, 0), face), BoundaryLocation.inside);
      expect(locateInFace(const V3(1, 0, 0), face), BoundaryLocation.boundary);
    },
  );
  test('tiny geometry is not collapsed into an arbitrary epsilon boundary', () {
    const tiny = 1e-150;
    final face = polygon([(0, 0), (tiny, 0), (tiny, tiny), (0, tiny)]);
    expect(
      locateInFace(const V3(tiny * .5, tiny * .5, 0), face),
      BoundaryLocation.inside,
    );
    expect(
      locateInFace(const V3(tiny * 2, tiny * .5, 0), face),
      BoundaryLocation.outside,
    );
    expect(
      locateInFace(const V3(0, tiny * .5, 0), face),
      BoundaryLocation.boundary,
    );
  });
  test('overflow in floating orientation falls back to exact dyadic signs', () {
    const large = 1e200;
    final face = polygon([
      (-large, -large),
      (large, -large),
      (large, large),
      (-large, large),
    ]);
    expect(locateInFace(const V3(0, 0, 0), face), BoundaryLocation.inside);
    expect(
      locateInFace(const V3(large * 2, 0, 0), face),
      BoundaryLocation.outside,
    );
  });
  test('explicit invalid input errors do not silently invent visibility', () {
    expect(
      () => locateInFace(const V3(0, 0, 0), polygon([(0, 0), (1, 0), (2, 0)])),
      throwsArgumentError,
    );
    expect(
      () =>
          locateInFace(V3(double.nan, 0, 0), polygon([(0, 0), (1, 0), (0, 1)])),
      throwsArgumentError,
    );
  });
}
