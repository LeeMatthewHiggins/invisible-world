import 'dart:math' as math;
import 'geometry.dart';
import 'paper_membership.dart';
import 'visibility/topology.dart' show edgeKey, vertexKey;

/// A line to audit against the paper's no-surface-piercing precondition.
class MaterialLine {
  final V3 a, b;
  const MaterialLine(this.a, this.b);
}

enum MaterialIssueKind {
  invalidFace,
  degenerateEdge,
  openEdge,
  nonManifoldEdge,
  inconsistentWinding,
  inwardComponent,
  facePiercing,
}

class MaterialGeometryIssue {
  final MaterialIssueKind kind;
  final String message;
  final int? faceIndex;
  const MaterialGeometryIssue(this.kind, this.message, {this.faceIndex});
  @override
  String toString() => message;
}

/// A rejected crossing of a bounded face by an edge's open interior.
class MaterialPiercing {
  final MaterialLine line;
  final int faceIndex;
  final double parameter;
  const MaterialPiercing(this.line, this.faceIndex, this.parameter);
  V3 get point => line.a + (line.b - line.a) * parameter;
}

class MaterialGeometryAudit {
  final List<MaterialGeometryIssue> issues;
  final List<MaterialPiercing> piercings;
  MaterialGeometryAudit._(
    List<MaterialGeometryIssue> issues,
    List<MaterialPiercing> piercings,
  ) : issues = List.unmodifiable(issues),
      piercings = List.unmodifiable(piercings);

  bool get isValid => issues.isEmpty;

  void throwIfInvalid() {
    if (!isValid) {
      throw ArgumentError('Invalid material geometry: ${issues.join('; ')}');
    }
  }
}

/// Read-only authoring/test audit; deliberately not run for every rendered frame.
///
/// Checks planar faces, exactly shared closed edges with opposite winding,
/// outward signed volume for each connected shell, and bounded-face piercings
/// of boundary edges and optional [lines]. It reports invalid input; it never
/// splits, repairs, or reseeds it. Each shell must describe an outward solid.
///
/// This is a floating-point diagnostic, not a proof of arbitrary solid validity:
/// coplanar face overlaps, self-intersecting loops, nested cavity shells, and
/// numerically unresolved near-contacts require separate authoring checks.
MaterialGeometryAudit auditMaterialGeometry(
  List<Face3> faces, {
  Iterable<MaterialLine> lines = const [],
}) {
  final audit = _MaterialAudit(faces);
  audit.validateFaces();
  if (audit.issues.isEmpty) {
    audit.checkEdges();
    audit.checkShells();
    audit.checkPiercings(lines);
  }
  return MaterialGeometryAudit._(audit.issues, audit.piercings);
}

class _AuditEdge {
  final MaterialLine line;
  final List<int> faces = [];
  final List<bool> forward = [];
  _AuditEdge(this.line);
}

class _MaterialAudit {
  final List<Face3> faces;
  final issues = <MaterialGeometryIssue>[];
  final piercings = <MaterialPiercing>[];
  final edges = <String, _AuditEdge>{};
  late final neighbors = List.generate(faces.length, (_) => <int>{});
  _MaterialAudit(this.faces);

  void validateFaces() {
    for (var i = 0; i < faces.length; i++) {
      try {
        validatePlanarFace(faces[i], index: i);
      } on ArgumentError catch (error) {
        issues.add(
          MaterialGeometryIssue(
            MaterialIssueKind.invalidFace,
            '$error',
            faceIndex: i,
          ),
        );
      }
    }
  }

  void checkEdges() {
    for (var fi = 0; fi < faces.length; fi++) {
      for (final loop in faces[fi].boundaries) {
        for (var i = 0; i < loop.length; i++) {
          _addEdge(loop[i], loop[(i + 1) % loop.length], fi);
        }
      }
    }
    for (final edge in edges.values) {
      _checkEdge(edge);
    }
  }

  void _addEdge(V3 a, V3 b, int face) {
    final ak = vertexKey(a), bk = vertexKey(b);
    if (ak == bk) {
      issues.add(
        MaterialGeometryIssue(
          MaterialIssueKind.degenerateEdge,
          'Zero-length edge on face $face',
          faceIndex: face,
        ),
      );
      return;
    }
    final edge = edges.putIfAbsent(
      edgeKey(a, b),
      () => _AuditEdge(MaterialLine(a, b)),
    );
    edge.faces.add(face);
    edge.forward.add(ak.compareTo(bk) < 0);
  }

  void _checkEdge(_AuditEdge edge) {
    final incident = edge.faces;
    if (incident.length != 2) {
      issues.add(
        MaterialGeometryIssue(
          incident.length == 1
              ? MaterialIssueKind.openEdge
              : MaterialIssueKind.nonManifoldEdge,
          'Edge ${edgeKey(edge.line.a, edge.line.b)} has ${incident.length} incident faces: $incident',
          faceIndex: incident.first,
        ),
      );
      return;
    }
    neighbors[incident[0]].add(incident[1]);
    neighbors[incident[1]].add(incident[0]);
    if (edge.forward[0] == edge.forward[1]) {
      issues.add(
        MaterialGeometryIssue(
          MaterialIssueKind.inconsistentWinding,
          'Faces $incident traverse their shared edge in the same direction',
          faceIndex: incident.first,
        ),
      );
    }
  }

  void checkShells() {
    // Signed volume is meaningful only after closed oriented adjacency passes.
    if (issues.isNotEmpty) return;
    final visited = <int>{};
    for (var i = 0; i < faces.length; i++) {
      if (visited.contains(i)) continue;
      final shell = _shell(i, visited);
      final origin = faces[i].vertices.first;
      var sixVolume = 0.0;
      for (final fi in shell) {
        sixVolume += _faceVolume(faces[fi], origin);
      }
      if (!sixVolume.isFinite || sixVolume <= 0) {
        issues.add(
          MaterialGeometryIssue(
            MaterialIssueKind.inwardComponent,
            'Shell starting at face $i has nonpositive or nonfinite signed volume: $sixVolume/6',
            faceIndex: i,
          ),
        );
      }
    }
  }

  List<int> _shell(int first, Set<int> visited) {
    final queue = <int>[first];
    visited.add(first);
    for (var i = 0; i < queue.length; i++) {
      for (final neighbor in neighbors[queue[i]]) {
        if (visited.add(neighbor)) queue.add(neighbor);
      }
    }
    return queue;
  }

  void checkPiercings(Iterable<MaterialLine> extraLines) {
    for (final line in [
      ...edges.values.map((edge) => edge.line),
      ...extraLines,
    ]) {
      for (var i = 0; i < faces.length; i++) {
        final t = _piercingParameter(line, faces[i]);
        if (t == null) continue;
        piercings.add(MaterialPiercing(line, i, t));
        issues.add(
          MaterialGeometryIssue(
            MaterialIssueKind.facePiercing,
            'Line ${edgeKey(line.a, line.b)} pierces face $i at parameter $t',
            faceIndex: i,
          ),
        );
      }
    }
  }
}

double _faceVolume(Face3 face, V3 origin) {
  var sum = 0.0;
  for (final loop in face.boundaries) {
    final a = loop.first - origin;
    for (var i = 1; i + 1 < loop.length; i++) {
      sum += a.dot((loop[i] - origin).cross(loop[i + 1] - origin));
    }
  }
  return sum;
}

double? _piercingParameter(MaterialLine line, Face3 face) {
  final a = line.a, b = line.b, n = face.normal, o = face.vertices.first;
  final da = n.dot(a - o), db = n.dot(b - o);
  final roundoff = faceRoundoff(face);
  if (da.abs() <= roundoff || db.abs() <= roundoff || da.sign == db.sign) {
    return null;
  }
  final t = da / (da - db);
  if (t <= 0 || t >= 1) return null;
  final hit = a + (b - a) * t;
  return locateInFace(hit, face) != BoundaryLocation.outside ? t : null;
}

// Face3 owns immutable copies of its boundaries, so these weak caches remain
// valid for its lifetime without retaining removed/animated scene geometry.
final _validatedFaces = Expando<bool>('validated planar face');
final _faceRoundoffs = Expando<double>('face coordinate roundoff');

/// Reject warped input instead of silently assigning it an arbitrary plane.
/// Tolerance is a roundoff allowance relative to the coordinates, not a
/// geometric gap or visibility bias. The old cliff residual was >0.08 units.
void validatePlanarFace(Face3 face, {int? index}) {
  if (_validatedFaces[face] == true) return;
  if (face.vertices.length < 3 || face.normal.length == 0) {
    throw ArgumentError('Degenerate face $index');
  }
  final n = face.normal, o = face.vertices.first;
  final tolerance = faceRoundoff(face);
  for (final loop in face.boundaries) {
    _validateBoundary(loop, n, o, tolerance, face, index);
  }
  _validatedFaces[face] = true;
}

void _validateBoundary(
  List<V3> loop,
  V3 normal,
  V3 origin,
  double tolerance,
  Face3 face,
  int? index,
) {
  if (loop.length < 3) throw ArgumentError('Invalid boundary on face $index');
  for (final p in loop) {
    if (!p.x.isFinite ||
        !p.y.isFinite ||
        !p.z.isFinite ||
        (normal.dot(p - origin)).abs() > tolerance) {
      throw ArgumentError(
        'Nonplanar/nonfinite face $index (${face.tag}); residual ${normal.dot(p - origin)}',
      );
    }
  }
}

double faceRoundoff(Face3 face) {
  final cached = _faceRoundoffs[face];
  if (cached != null) return cached;
  var scale = 1.0;
  for (final loop in face.boundaries) {
    for (final p in loop) {
      scale = math.max(
        scale,
        math.max(p.x.abs(), math.max(p.y.abs(), p.z.abs())),
      );
    }
  }
  return _faceRoundoffs[face] = scale * 128 * 2.220446049250313e-16;
}
