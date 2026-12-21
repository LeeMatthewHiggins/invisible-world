import 'package:flutter_test/flutter_test.dart';
import 'package:invisible_world/geometry.dart';
import 'package:invisible_world/lab.dart' show boxFaces;
import 'package:invisible_world/material_geometry.dart';

Face3 _square() =>
    Face3(const [V3(-1, -1, 0), V3(1, -1, 0), V3(1, 1, 0), V3(-1, 1, 0)]);
List<Face3> _box() => boxFaces(const V3(0, 0, 0), const V3(2, 2, 2));
Face3 _reversed(Face3 face) => Face3(face.vertices.reversed.toList());

void main() {
  test('a line through the z=0 square is rejected, never partitioned', () {
    final square = _square();
    const line = MaterialLine(V3(0, 0, -1), V3(0, 0, 1));
    final audit = auditMaterialGeometry([square], lines: [line]);
    expect(audit.isValid, isFalse);
    expect(audit.piercings, hasLength(1));
    final crossing = audit.piercings.single;
    expect(crossing.faceIndex, 0);
    expect(crossing.parameter, .5);
    expect(crossing.point.z, 0);
    expect(identical(crossing.line, line), isTrue);
    expect(audit.throwIfInvalid, throwsArgumentError);
    expect(square.vertices, hasLength(4));
    expect(line.a.z, -1);
    expect(line.b.z, 1);
  });

  test(
    'closed outward solids and separated assemblies satisfy the contract',
    () {
      final faces = [
        ..._box(),
        ...boxFaces(const V3(4, 0, 0), const V3(1, 1, 1)),
      ];
      final audit = auditMaterialGeometry(faces);
      expect(audit.issues, isEmpty);
      expect(audit.piercings, isEmpty);
      expect(audit.throwIfInvalid, returnsNormally);
      expect(auditMaterialGeometry([]).isValid, isTrue);
    },
  );

  test('open boundaries and inconsistent winding are explicitly reported', () {
    final box = _box();
    final open = auditMaterialGeometry(box.sublist(1));
    expect(
      open.issues.any((i) => i.kind == MaterialIssueKind.openEdge),
      isTrue,
    );
    final reversedFace = auditMaterialGeometry([
      _reversed(box.first),
      ...box.skip(1),
    ]);
    expect(
      reversedFace.issues.any(
        (i) => i.kind == MaterialIssueKind.inconsistentWinding,
      ),
      isTrue,
    );
    final reversedSolid = auditMaterialGeometry(box.map(_reversed).toList());
    expect(
      reversedSolid.issues.any(
        (i) => i.kind == MaterialIssueKind.inwardComponent,
      ),
      isTrue,
    );
  });

  test('nonmanifold shared edges are not accepted as closed topology', () {
    final faces = _box();
    final audit = auditMaterialGeometry([...faces, faces.first]);
    expect(
      audit.issues.any((i) => i.kind == MaterialIssueKind.nonManifoldEdge),
      isTrue,
    );
  });

  test(
    'intersecting closed boxes fail instead of obtaining fresh interval seeds',
    () {
      final faces = [
        ..._box(),
        ...boxFaces(const V3(.7, .4, .2), const V3(2, 2, 2)),
      ];
      final audit = auditMaterialGeometry(faces);
      expect(audit.piercings, isNotEmpty);
      expect(
        audit.issues.every((i) => i.kind == MaterialIssueKind.facePiercing),
        isTrue,
      );
      expect(audit.throwIfInvalid, throwsArgumentError);
    },
  );

  test(
    'endpoint contacts, coplanar lines, and lines missing a face do not pierce',
    () {
      final audit = auditMaterialGeometry(
        [_square()],
        lines: const [
          MaterialLine(V3(0, 0, 0), V3(0, 0, 2)),
          MaterialLine(V3(-.5, 0, 0), V3(.5, 0, 0)),
          MaterialLine(V3(2, 0, -1), V3(2, 0, 1)),
        ],
      );
      expect(audit.piercings, isEmpty);
      // The isolated sheet still has an open boundary: a line test cannot certify a solid.
      expect(audit.isValid, isFalse);
    },
  );

  test('a face hole does not falsely report a physical piercing', () {
    final face = Face3(
      const [V3(-2, -2, 0), V3(2, -2, 0), V3(2, 2, 0), V3(-2, 2, 0)],
      holes: const [
        [V3(-1, -1, 0), V3(-1, 1, 0), V3(1, 1, 0), V3(1, -1, 0)],
      ],
    );
    final audit = auditMaterialGeometry(
      [face],
      lines: const [
        MaterialLine(V3(0, 0, -1), V3(0, 0, 1)),
        MaterialLine(V3(1.5, 0, -1), V3(1.5, 0, 1)),
      ],
    );
    expect(audit.piercings, hasLength(1));
    expect(audit.piercings.single.point.x, 1.5);
  });

  test('nonplanar input is reported before topology or intersection tests', () {
    final warped = Face3(const [
      V3(-1, -1, 0),
      V3(1, -1, 0),
      V3(1, 1, .2),
      V3(-1, 1, 0),
    ]);
    final audit = auditMaterialGeometry([warped]);
    expect(audit.issues.single.kind, MaterialIssueKind.invalidFace);
    expect(audit.throwIfInvalid, throwsArgumentError);
  });
}
