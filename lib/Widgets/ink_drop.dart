import 'dart:math';
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../theme.dart';
import 'movement.dart';

const _radius = 7.0;

/// Where the drop hits a bubble of this [size]: near the corner that points at the send button, which is on the [left]
/// in Arabic.
Offset _corner(Size size, bool left) {
  final x = max(size.width - 18, size.width / 2);
  return Offset(left ? size.width - x : x, max(size.height - 18, size.height / 2));
}

/// Writes a new question in ink: a drop flies from the button [from] and spreads into the bubble [child].
class InkDrop extends StatefulWidget {
  const InkDrop({
    super.key,
    required this.child,
    required this.decoration,
    required this.padding,
    this.animate = true,
    this.from,
  });

  /// The words. They come when the ink is there.
  final Widget child;

  /// The look of the dry bubble.
  final BoxDecoration decoration;
  final EdgeInsets padding;

  /// Whether the question is new. Only read once.
  final bool animate;

  /// The button that was pressed. Without it there is no drop, only the ink.
  final GlobalKey? from;

  @override
  State<InkDrop> createState() => _InkDropState();
}

class _InkDropState extends State<InkDrop> with SingleTickerProviderStateMixin, PlayOnce {
  /// The part of the time that the drop is in the air. Then the bubble also has its room, see [Appear].
  static const _landed = .4;

  final _bubble = GlobalKey();

  @override
  bool get animate => widget.animate;
  @override
  int get length => 700;
  @override
  Curve get curve => Curves.linear;

  Animation<double> _part(double begin, double end, Curve curve) =>
      CurveTween(curve: Interval(begin, end, curve: curve)).animate(played);

  late final _flight = _part(0, _landed, Curves.easeInOutSine);
  late final _spread = _part(_landed, 1, Curves.easeOutCubic);
  late final _words = _part(.52, .85, Curves.easeOut);

  @override
  Widget build(BuildContext context) {
    final left = context.rightToLeft;
    final wet = Theme.of(context).colorScheme.marker; // like the send button
    return Flying(
      on: widget.from != null,
      flight: _flight,
      painter: (overlay) => DropPainter(
        flight: _flight,
        color: wet,
        from: widget.from!,
        to: _bubble,
        overlay: overlay,
        left: left,
      ),
      child: AnimatedBuilder(
        key: _bubble,
        animation: played,
        builder: (_, child) => ClipPath(
          clipBehavior: _spread.isCompleted ? Clip.none : Clip.antiAlias,
          clipper: InkClipper(_spread, left: left),
          child: CustomPaint(
            painter: _InkPainter(_spread, wet: wet, dry: widget.decoration, left: left),
            child: child,
          ),
        ),
        child: Padding(
          padding: widget.padding,
          child: FadeTransition(opacity: _words, child: widget.child),
        ),
      ),
    );
  }
}

/// Paints the drop on its way from one widget to another. Both may move meanwhile.
class DropPainter extends CustomPainter {
  DropPainter({
    required this.flight,
    required this.color,
    required this.from,
    required this.to,
    required this.overlay,
    this.left = false,
  }) : super(repaint: flight);

  final Animation<double> flight;
  final Color color;
  final GlobalKey from, to;
  final OverlayState overlay;
  final bool left;

  /// Where the drop is now, or null when one of the widgets is gone.
  Offset? get place => _at(flight.value);

  Offset? _at(double t) {
    final start = _point(from, (size) => size.center(Offset.zero)),
        end = _point(to, (size) => _corner(size, left));
    if (start == null || end == null) return null;
    // A small curve to the side of the text.
    final bend = Offset(
      left ? max(start.dx, end.dx) + 44 : min(start.dx, end.dx) - 44,
      (start.dy + end.dy) / 2,
    );
    return Offset.lerp(Offset.lerp(start, bend, t), Offset.lerp(bend, end, t), t);
  }

  Offset? _point(GlobalKey key, Offset Function(Size) inside) {
    final box = key.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(inside(box.size), ancestor: overlay.context.findRenderObject());
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = flight.value;
    final head = _at(t), before = _at(max(0, t - .12));
    if (head == null || before == null) return;
    final way = head - before;
    // The faster it is, the longer its tail.
    final tail = min(way.distance, 14.0) + _radius;
    canvas
      ..save()
      ..translate(head.dx, head.dy)
      ..rotate(way.direction)
      ..drawPath(
        Path()
          ..moveTo(-tail, 0)
          ..quadraticBezierTo(-_radius * .8, -_radius, 0, -_radius)
          ..arcToPoint(const Offset(0, _radius), radius: const Radius.circular(_radius))
          ..quadraticBezierTo(-_radius * .8, _radius, -tail, 0)
          ..close(),
        Paint()..color = color,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(DropPainter old) => old.color != color || old.flight != flight;
}

/// How far the ink has come from the [_corner]. At the end also the lowest wave is past the far side.
double _front(Size size, double spread) => lerpDouble(_radius, _corner(size, false).distance + 12, spread)!;

/// Paints the bubble: wet where the ink arrives, dry behind it.
class _InkPainter extends CustomPainter {
  _InkPainter(this.spread, {required this.wet, required this.dry, required this.left})
    : super(repaint: spread);

  final Animation<double> spread;
  final Color wet;
  final BoxDecoration dry;
  final bool left;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = dry.color!;
    if (!spread.isCompleted) {
      final edge = Color.lerp(wet, dry.color, Curves.easeInQuad.transform(spread.value))!;
      paint.shader = RadialGradient(
        colors: [Color.lerp(edge, dry.color, spread.value)!, edge],
        stops: const [.3, 1],
      ).createShader(Rect.fromCircle(center: _corner(size, left), radius: _front(size, spread.value)));
    }
    canvas.drawPath(dry.getClipPath(Offset.zero & size, TextDirection.ltr), paint);
  }

  @override
  bool shouldRepaint(_InkPainter old) => old.spread != spread || old.wet != wet || old.dry != dry;
}

/// Shows as much of a bubble as the ink has reached.
class InkClipper extends CustomClipper<Path> {
  InkClipper(this.spread, {this.left = false}) : super(reclip: spread);

  final Animation<double> spread;
  final bool left;

  @override
  Path getClip(Size size) {
    if (spread.value == 0) return Path();
    final center = _corner(size, left), front = _front(size, spread.value);
    final wave = min(1, front / 60); // a small stain is still round
    final points = max(60, front * 2).round(); // one for every 3 pixels of the edge
    return Path()
      ..addPolygon([for (var i = 0; i < points; i++) center + _edge(2 * pi * i / points, front, wave)], true);
  }

  /// The waves have the same size everywhere, so also a flat bubble shows some of them.
  Offset _edge(double angle, double front, num wave) {
    final height = front * sin(angle);
    return Offset.fromDirection(
      angle,
      front + wave * (7 * sin(height / 9 + front / 40) + 3 * sin(height / 5 - front / 25)),
    );
  }

  @override
  bool shouldReclip(InkClipper old) => old.spread != spread;
}
