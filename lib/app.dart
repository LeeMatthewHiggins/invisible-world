import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/gestures.dart';

import 'demo_model.dart';
import 'ui/demo_painter.dart';
import 'ui/control_layout.dart';

class InvisibleWorld extends StatefulWidget {
  const InvisibleWorld({super.key});
  @override
  State<InvisibleWorld> createState() => _InvisibleWorldState();
}

class _InvisibleWorldState extends State<InvisibleWorld>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final model = DemoModel();
  final focus = FocusNode();
  late final Ticker ticker;
  Duration previous = Duration.zero;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ticker = createTicker((elapsed) {
      final dt = (elapsed - previous).inMicroseconds / 1e6;
      previous = elapsed;
      model.tick(dt);
    })..start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ticker.dispose();
    focus.dispose();
    model.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) model.clearInput();
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Focus(
      focusNode: focus,
      autofocus: true,
      onFocusChange: (focused) {
        if (!focused) model.clearInput();
      },
      onKeyEvent: (_, event) {
        model.key(event);
        return KeyEventResult.handled;
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.precise,
        onHover: (e) => model.setHover(e.localPosition),
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) {
            focus.requestFocus();
            model.down(e.localPosition, e.pointer);
          },
          onPointerMove: (e) => model.move(e.localPosition, e.pointer),
          onPointerUp: (e) => model.up(e.localPosition, e.pointer),
          onPointerCancel: (e) => model.cancel(e.pointer),
          onPointerSignal: (e) {
            if (e is PointerScrollEvent && !model.help) {
              model.zoom = (model.zoom + e.scrollDelta.dy * .012).clamp(8, 38);
              model.refresh();
            }
          },
          child: ListenableBuilder(
            listenable: model.controlsChanged,
            builder: (context, child) => LayoutBuilder(
              builder: (context, constraints) {
                final layout = DemoLayout(model, constraints.biggest);
                model.installControls(layout.controls, layout.probeRect);
                return CustomPaint(
                  painter: DemoPainter(model),
                  size: Size.infinite,
                );
              },
            ),
          ),
        ),
      ),
    ),
  );
}
