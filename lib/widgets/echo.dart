import 'dart:math';

import 'package:flutter/material.dart';

import '../models/contact.dart';
import '../theme.dart';

/// The person's tile sending out echoes of its own shape.
///
/// While a call rings they travel outward at a steady pace. Once connected
/// they sit still and swell with the other person's voice.
class Echo extends StatefulWidget {
  const Echo({
    super.key,
    required this.person,
    required this.ringing,
    this.level,
  });

  final Contact person;
  final bool ringing;
  final ValueNotifier<double>? level;

  @override
  State<Echo> createState() => _EchoState();
}

class _EchoState extends State<Echo> with SingleTickerProviderStateMixin {
  late final _loop =
      AnimationController(vsync: this, duration: const Duration(seconds: 3));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(Echo old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final move = widget.ringing && !MediaQuery.disableAnimationsOf(context);
    if (move && !_loop.isAnimating) {
      _loop.repeat();
    } else if (!move && _loop.isAnimating) {
      _loop.stop();
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = PersonColor.of(widget.person);
    return ExcludeSemantics(
      child: LayoutBuilder(builder: (context, box) {
        final tile = min(132.0, box.biggest.shortestSide * .46);
        if (tile < 40) return const SizedBox.shrink();
        return ValueListenableBuilder<double>(
          valueListenable: widget.level ?? ValueNotifier(0),
          builder: (context, level, _) => TweenAnimationBuilder<double>(
            tween: Tween(end: min(1, sqrt(level) * 1.6)),
            duration: const Duration(milliseconds: 180),
            builder: (context, loud, _) => AnimatedBuilder(
              animation: _loop,
              builder: (context, child) => CustomPaint(
                painter: _EchoPainter(
                  color: color.on,
                  tile: tile,
                  travel: widget.ringing ? _loop.value : null,
                  loud: loud,
                ),
                child: child,
              ),
              child: Center(
                child: Container(
                  width: tile,
                  height: tile,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: color.on,
                    borderRadius: BorderRadius.circular(tile * .32),
                  ),
                  child: Text(
                    widget.person.initials,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      fontFamily: displayFont,
                      fontSize: tile * .42,
                      height: 1,
                      fontWeight: FontWeight.w700,
                      color: color.fill,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }),
    );
  }
}

class _EchoPainter extends CustomPainter {
  _EchoPainter({
    required this.color,
    required this.tile,
    required this.travel,
    required this.loud,
  });

  final Color color;
  final double tile;
  final double? travel;
  final double loud;

  static const _count = 3;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    for (var i = _count; i >= 1; i--) {
      final double grow, alpha;
      if (travel != null) {
        final t = (travel! + i / _count) % 1;
        grow = t * 1.7;
        alpha = .26 * (1 - t);
      } else {
        grow = i * (.14 + .34 * loud);
        alpha = .2 - i * .045;
      }
      final side = tile * (1 + grow);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: center, width: side, height: side),
          Radius.circular(side * .32),
        ),
        Paint()..color = color.withValues(alpha: alpha),
      );
    }
  }

  @override
  bool shouldRepaint(_EchoPainter old) =>
      old.travel != travel || old.loud != loud || old.color != color;
}
