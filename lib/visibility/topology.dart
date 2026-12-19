import '../geometry.dart';

// V3 is immutable. A weak identity cache avoids repeatedly formatting the
// same coordinates without rounding or retaining discarded animated meshes.
final vertexKeys = Expando<String>('exact vertex coordinates');
String vertexKey(V3 p) => vertexKeys[p] ??=
    '${p.x == 0 ? 0 : p.x},${p.y == 0 ? 0 : p.y},${p.z == 0 ? 0 : p.z}';
String edgeKey(V3 a, V3 b) {
  final ak = vertexKey(a), bk = vertexKey(b);
  return ak.compareTo(bk) <= 0 ? '$ak/$bk' : '$bk/$ak';
}

class OrientedEdge {
  final V3 a, b;
  final Face3 face;
  final bool front;
  const OrientedEdge(this.a, this.b, this.face, this.front);
}
