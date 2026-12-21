import '../renderer.dart';

/// A selection within one immutable trace. Exact event positions belong to the
/// following span; the last span owns the terminal endpoint.
class LabInspection {
  final QiTrace trace;
  final int spanIndex;
  final int? eventIndex;

  LabInspection(this.trace, double position)
    : spanIndex = _spanAt(trace, position),
      eventIndex = _nearestEvent(trace, position);

  QiSpan get span => trace.spans[spanIndex];
  QiCrossing? get event =>
      eventIndex == null ? null : trace.crossings[eventIndex!];
  int? get before => eventIndex == null ? null : trace.spans[eventIndex!].count;
  int? get after =>
      eventIndex == null ? null : trace.spans[eventIndex! + 1].count;

  static int _spanAt(QiTrace trace, double position) {
    for (var i = 0; i + 1 < trace.spans.length; i++) {
      if (position < trace.spans[i].end) return i;
    }
    return trace.spans.length - 1;
  }

  static int? _nearestEvent(QiTrace trace, double position) {
    int? nearest;
    var distance = double.infinity;
    for (var i = 0; i < trace.crossings.length; i++) {
      final candidate = (trace.crossings[i].t - position).abs();
      if (candidate < distance) {
        nearest = i;
        distance = candidate;
      }
    }
    return nearest;
  }
}
