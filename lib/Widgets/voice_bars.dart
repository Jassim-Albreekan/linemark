import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme.dart';

/// Shows that the phone hears you: one bar for each moment, as high as it was loud. The newest is at the end.
///
/// It only draws when the sound changes, so silence costs nothing.
class VoiceBars extends StatefulWidget {
  const VoiceBars(this.level, {super.key});

  /// How loud it is now, from 0 to 1.
  final ValueListenable<double> level;

  @override
  State<VoiceBars> createState() => _VoiceBarsState();
}

class _VoiceBarsState extends State<VoiceBars> with SingleTickerProviderStateMixin {
  final _levels = List.filled(60, 0.0, growable: true);
  late final _step = AnimationController(vsync: this, value: 1, duration: const Duration(milliseconds: 120));

  @override
  void initState() {
    super.initState();
    widget.level.addListener(_hear);
  }

  @override
  void didUpdateWidget(VoiceBars old) {
    super.didUpdateWidget(old);
    if (old.level == widget.level) return;
    old.level.removeListener(_hear);
    widget.level.addListener(_hear);
  }

  void _hear() {
    if (_step.isAnimating) {
      _levels.last = max(_levels.last, widget.level.value); // the bar that is growing takes the loudest
      return;
    }
    _levels
      ..removeAt(0)
      ..add(widget.level.value);
    _step.forward(from: 0);
  }

  @override
  void dispose() {
    widget.level.removeListener(_hear);
    _step.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: const Size(double.infinity, 24),
      painter: VoicePainter(_levels, _step, Theme.of(context).colorScheme.accent),
    ),
  );
}

/// Draws [VoiceBars]. Older bars get paler, and move away from the newest one.
class VoicePainter extends CustomPainter {
  VoicePainter(this.levels, this.step, this.color) : super(repaint: step);

  final List<double> levels;

  /// From 0 to 1 while a new bar comes in.
  final Animation<double> step;
  final Color color;

  static const _width = 3.0, _gap = 3.0;

  /// The bars that fit in [size], from the oldest to the newest.
  Iterable<Rect> bars(Size size) sync* {
    final count = min(levels.length, size.width ~/ (_width + _gap));
    for (var back = count - 1; back >= 0; back--) {
      final level = levels[levels.length - 1 - back] * (back == 0 ? step.value : 1);
      final x = size.width - (back + step.value) * (_width + _gap);
      final height = _width + (size.height - _width) * level;
      yield Rect.fromLTWH(x, (size.height - height) / 2, _width, height);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    for (final bar in bars(size)) {
      final strength = (.15 + .85 * bar.left / size.width).clamp(0.0, 1.0);
      canvas.drawRRect(
        RRect.fromRectAndRadius(bar, const Radius.circular(_width / 2)),
        Paint()..color = color.withValues(alpha: strength),
      );
    }
  }

  @override
  bool shouldRepaint(VoicePainter old) => old.color != color;
}
