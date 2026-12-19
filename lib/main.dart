import 'package:flutter/widgets.dart';
import 'app.dart';

export 'app.dart' show InvisibleWorld;
export 'demo_model.dart';
export 'ui/control.dart' show Hit;
export 'ui/demo_painter.dart' show DemoPainter;

void main() => runApp(const InvisibleWorld());
