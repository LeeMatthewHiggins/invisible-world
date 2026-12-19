import 'package:flutter/services.dart';

class Hit {
  final Rect rect;
  final VoidCallback action;
  final String label;
  final LogicalKeyboardKey? hold;
  final bool selected;
  final Color? fill;
  final double font;
  Hit(
    this.rect,
    this.action,
    this.label, {
    this.hold,
    this.selected = false,
    this.fill,
    this.font = 13,
  });
}
