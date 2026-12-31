import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../theme.dart';

/// Runs once from 0 to 1 when the widget is new. Old content starts at 1.
///
/// Give a list of new things rising values of [order], and they come one after the other.
mixin PlayOnce<T extends StatefulWidget> on State<T>, SingleTickerProviderStateMixin<T> {
  /// Whether there is something to show. False for everything that was here before.
  bool get animate;

  /// How many others come first.
  int get order => 0;

  /// The time of the movement itself, in milliseconds.
  int get length => 280;

  Curve get curve => Curves.easeOutCubic;

  late final _time = AnimationController(vsync: this, value: animate ? 0 : 1);

  /// Where the movement is now.
  late final Animation<double> played;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final wait = order * 50;
    played = CurvedAnimation(
      parent: _time,
      curve: Interval(wait / (wait + length), 1, curve: curve),
    );
    _time.duration = motion(context, wait + length);
    if (animate) _time.forward();
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }
}

/// Fades in new content while it rises to its place.
class Appear extends StatefulWidget {
  const Appear({super.key, required this.child, this.animate = true, this.order = 0, this.grow = false});

  final Widget child;

  /// Whether the content is new. Only read once.
  final bool animate;

  /// How many others come first.
  final int order;

  /// Whether it makes its own room little by little. In a chat, which is anchored at the bottom, the content then
  /// comes out from behind the question box and pushes the older messages up.
  final bool grow;

  @override
  State<Appear> createState() => _AppearState();
}

class _AppearState extends State<Appear> with SingleTickerProviderStateMixin, PlayOnce {
  @override
  bool get animate => widget.animate;
  @override
  int get order => widget.order;

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: played,
    child: AnimatedBuilder(
      animation: played,
      builder: (_, child) => widget.grow
          ? Align(alignment: Alignment.topCenter, heightFactor: played.value, child: child)
          : Transform.translate(offset: Offset(0, 16 * (1 - played.value)), child: child),
      child: widget.child,
    ),
  );
}

/// Paints over the whole page until [flight] is at 1. For something that goes from one place to another.
class Flying extends StatefulWidget {
  const Flying({super.key, required this.flight, required this.painter, required this.child, this.on = true});

  final Animation<double> flight;

  /// Paints on the whole [OverlayState]. Both places can move meanwhile, so it should ask for them in each picture.
  final CustomPainter Function(OverlayState overlay) painter;
  final Widget child;

  /// Whether anything flies. Only read once.
  final bool on;

  @override
  State<Flying> createState() => _FlyingState();
}

class _FlyingState extends State<Flying> {
  final _air = OverlayPortalController();
  late final _flight = widget.flight;

  @override
  void initState() {
    super.initState();
    if (!widget.on || _flight.value >= 1) return;
    _air.show();
    _flight.addListener(_land);
  }

  void _land() {
    if (_flight.value < 1) return;
    _flight.removeListener(_land);
    _air.hide();
  }

  @override
  void dispose() {
    if (_air.isShowing) _flight.removeListener(_land);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OverlayPortal(
    controller: _air,
    overlayChildBuilder: (_) => IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(size: Size.infinite, painter: widget.painter(Overlay.of(context))),
      ),
    ),
    child: widget.child,
  );
}

/// Changes over to [child] when it has another key. With the same key it is only updated.
///
/// The old one is gone before the new one comes, so two texts never stand on each other. Only with [up] or [scale]
/// they pass each other.
class Swap extends StatelessWidget {
  const Swap({
    super.key,
    required this.child,
    this.up = false,
    this.scale = false,
    this.alignment = Alignment.center,
    this.fit = StackFit.loose,
  });

  final Widget child;

  /// Whether the old one leaves at the top and the new one comes from below.
  final bool up;

  /// Whether they also shrink and grow. Good for icons, not for text.
  final bool scale;

  /// How the two stand on each other in the meantime.
  final AlignmentGeometry alignment;
  final StackFit fit;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: motion(context, 200),
    switchInCurve: up || scale ? Curves.easeOutCubic : const Interval(.4, 1),
    switchOutCurve: up || scale ? Curves.easeInCubic : const Interval(.6, 1),
    layoutBuilder: (now, before) => Stack(
      alignment: alignment,
      fit: fit,
      children: [
        // All are wrapped the same way. Else the old one is built again when it starts to leave, and scrolls back.
        for (final one in [...before, ?now]) IgnorePointer(key: one.key, ignoring: one != now, child: one),
      ],
    ),
    transitionBuilder: (child, animation) {
      var moving = child;
      if (scale) {
        moving = ScaleTransition(scale: Tween(begin: .5, end: 1.0).animate(animation), child: moving);
      }
      if (up) {
        final from = Offset(0, child.key == this.child.key ? 1 : -1);
        moving = SlideTransition(
          position: Tween(begin: from, end: Offset.zero).animate(animation),
          child: moving,
        );
      }
      return FadeTransition(opacity: animation, child: moving);
    },
    child: child,
  );
}

/// Says no: shakes its child each time [times] gets higher.
class Shake extends StatefulWidget {
  const Shake({super.key, required this.times, required this.child});

  final int times;
  final Widget child;

  @override
  State<Shake> createState() => _ShakeState();
}

class _ShakeState extends State<Shake> with SingleTickerProviderStateMixin {
  late final _time = AnimationController(vsync: this, value: 1);

  @override
  void didUpdateWidget(Shake old) {
    super.didUpdateWidget(old);
    if (widget.times <= old.times) return;
    _time.duration = motion(context, 360);
    _time.forward(from: 0);
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _time,
    builder: (_, child) => Transform.translate(
      offset: Offset(_time.value == 1 ? 0 : sin(_time.value * pi * 5) * 8 * (1 - _time.value), 0),
      child: child,
    ),
    child: widget.child,
  );
}

/// Shows for a moment that something is done, such as a check instead of the copy icon.
mixin Flash<T extends StatefulWidget> on State<T> {
  Timer? _end;

  /// Whether the moment is now.
  bool get flashing => _end?.isActive ?? false;

  /// Starts the moment, or starts it again.
  void flash() {
    _end?.cancel();
    setState(() => _end = Timer(const Duration(milliseconds: 1400), () => setState(() {})));
  }

  @override
  void dispose() {
    _end?.cancel();
    super.dispose();
  }
}

/// Fills the space behind [child] with the marker, in reading direction. Only for proof, like the marker itself.
class MarkerFill extends StatefulWidget {
  const MarkerFill({super.key, required this.child, this.animate = false, this.order = 0});

  final Widget child;

  /// Whether the proof is new. Only read once.
  final bool animate;

  /// How many others come first.
  final int order;

  @override
  State<MarkerFill> createState() => _MarkerFillState();
}

class _MarkerFillState extends State<MarkerFill> with SingleTickerProviderStateMixin, PlayOnce {
  @override
  bool get animate => widget.animate;
  @override
  int get order => widget.order;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _MarkerPainter(played, Theme.of(context).colorScheme.marker, context.rightToLeft),
    child: widget.child,
  );
}

class _MarkerPainter extends CustomPainter {
  _MarkerPainter(this.filled, this.color, this.fromRight) : super(repaint: filled);

  final Animation<double> filled;
  final Color color;
  final bool fromRight;

  @override
  void paint(Canvas canvas, Size size) => canvas
    ..mirror(size, fromRight)
    ..drawRRect(
      RRect.fromLTRBR(0, 0, size.width * filled.value, size.height, const Radius.circular(8)),
      Paint()..color = color,
    );

  @override
  bool shouldRepaint(_MarkerPainter old) => old.color != color || old.filled != filled;
}

/// A progress bar that glides to its next [value]. Null means that the end is not known.
class SmoothProgress extends StatelessWidget {
  const SmoothProgress(this.value, {super.key});

  final double? value;

  @override
  Widget build(BuildContext context) => value == null
      ? const LinearProgressIndicator()
      : TweenAnimationBuilder(
          tween: Tween(end: value),
          duration: motion(context, 320),
          builder: (_, at, _) => LinearProgressIndicator(value: at),
        );
}

/// Grows and shrinks smoothly to the size of its [child]. The top edge stays where it is.
class Resize extends StatelessWidget {
  const Resize({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final time = motion(context, 160);
    // [AnimatedSize] fails with no time at all.
    if (time == Duration.zero) return child;
    return AnimatedSize(
      duration: time,
      curve: Curves.easeOut,
      alignment: AlignmentDirectional.topStart,
      child: child,
    );
  }
}

/// A name to choose from. The chosen one stands on a stroke of the marker.
class Chosen extends StatelessWidget {
  const Chosen({super.key, required this.on, required this.child, this.fromRight});

  final bool on;
  final Widget child;

  /// Where the stroke begins. Null for the side where the lines of the app begin.
  final bool? fromRight;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
    tween: Tween<double>(end: on ? 1 : 0),
    duration: motion(context),
    curve: Curves.easeOutCubic,
    builder: (context, long, name) => CustomPaint(
      foregroundPainter: _ChosenPainter(
        long,
        Theme.of(context).colorScheme.accent,
        fromRight ?? context.rightToLeft,
      ),
      child: name,
    ),
    child: Padding(padding: const EdgeInsets.only(bottom: 5), child: child),
  );
}

class _ChosenPainter extends CustomPainter {
  const _ChosenPainter(this.long, this.color, this.fromRight);

  final double long;
  final Color color;
  final bool fromRight;

  @override
  void paint(Canvas canvas, Size size) {
    if (long == 0) return;
    final h = size.height, w = size.width * long;
    canvas
      ..mirror(size, fromRight)
      ..drawPath(
        Path()
          ..addPolygon([Offset(0, h - 4), Offset(w, h - 4), Offset(max(0, w - 3), h), Offset(0, h)], true),
        Paint()..color = color,
      );
  }

  @override
  bool shouldRepaint(_ChosenPainter old) =>
      old.long != long || old.color != color || old.fromRight != fromRight;
}
