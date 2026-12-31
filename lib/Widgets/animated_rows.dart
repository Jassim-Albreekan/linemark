import 'package:flutter/material.dart';

import '../theme.dart';

/// A sliver list that shows what changed: a new row opens, and a deleted one is crossed out before it closes.
///
/// Only one change at a time is shown. If many rows come at once, or an old one falls out because a new one came, they
/// are simply there or gone, because then nobody added or deleted them.
class AnimatedRows<T> extends StatefulWidget {
  const AnimatedRows({
    super.key,
    required this.items,
    required this.idOf,
    required this.row,
    required this.empty,
  });

  final List<T> items;

  /// The ID that makes two items the same row.
  final Object Function(T item) idOf;

  /// Builds a row. Put the name in a [CrossedOut].
  final Widget Function(BuildContext context, T item) row;

  /// The sliver for an empty list. It waits until the last row is gone.
  final Widget empty;

  @override
  State<AnimatedRows<T>> createState() => _AnimatedRowsState<T>();
}

typedef _Shown<T> = ({Object id, T item, bool leaving});

class _AnimatedRowsState<T> extends State<AnimatedRows<T>> with TickerProviderStateMixin {
  late List<_Shown<T>> _rows = [
    for (final item in widget.items) (id: widget.idOf(item), item: item, leaving: false),
  ];

  /// The time of each row that moves now: 1 is an open row.
  ///
  /// It is here and not in the row, so that a row out of view also comes to its end.
  final _moving = <Object, AnimationController>{};

  AnimationController _time(Object id, {required double from}) => _moving.putIfAbsent(id, () {
    final time = AnimationController(vsync: this, value: from, duration: const Duration(milliseconds: 620));
    return time..addStatusListener((status) {
      if (status.isAnimating) return;
      setState(() {
        _moving.remove(id);
        if (status.isDismissed) _rows = [..._rows.where((r) => r.id != id)];
      });
      time.dispose();
    });
  });

  @override
  void didUpdateWidget(AnimatedRows<T> old) {
    super.didUpdateWidget(old);
    final before = {for (final r in _rows.where((r) => !r.leaving)) r.id};
    final now = {for (final item in widget.items) widget.idOf(item)};
    final added = now.difference(before), removed = before.difference(now);
    final move = motion(context) != Duration.zero;
    final crossOut = move && added.isEmpty && removed.length == 1;
    final next = [for (final item in widget.items) (id: widget.idOf(item), item: item, leaving: false)];
    for (final (i, r) in _rows.indexed) {
      if (now.contains(r.id) || !(r.leaving || crossOut)) continue;
      // It stays below the row that was above it.
      final above = _rows.take(i).map((r) => r.id).toSet();
      final place = next.lastIndexWhere((r) => above.contains(r.id)) + 1;
      next.insert(place, (id: r.id, item: r.item, leaving: true));
    }
    _rows = next;
    for (final id in added) {
      // A row that was leaving comes back from where it is.
      if (_moving.containsKey(id) || move && added.length == 1) _time(id, from: 0).forward();
    }
    if (crossOut) _time(removed.single, from: 1).reverse();
  }

  @override
  void dispose() {
    for (final time in _moving.values) {
      time.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_rows.isEmpty) return widget.empty;
    return SliverList.builder(
      itemCount: _rows.length,
      // Without this, a row starts again each time one above it comes or goes.
      findChildIndexCallback: (key) {
        final i = _rows.indexWhere((r) => ValueKey(r.id) == key);
        return i < 0 ? null : i;
      },
      itemBuilder: (context, i) {
        final r = _rows[i];
        return _Row(
          key: ValueKey(r.id),
          time: _moving[r.id] ?? kAlwaysCompleteAnimation,
          leaving: r.leaving,
          child: widget.row(context, r.item),
        );
      },
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({super.key, required this.time, required this.leaving, required this.child});

  /// 1 is an open row. Going down, it waits until the dialog is closed, then the line is drawn, then the row closes.
  final Animation<double> time;
  final bool leaving;
  final Widget child;

  static final _open = CurveTween(curve: const Interval(0, .4, curve: Curves.easeInOutCubic));
  static final _crossed = CurveTween(curve: const Interval(.2, .6, curve: Curves.easeInOutCubic));

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: leaving,
    child: ExcludeSemantics(
      excluding: leaving,
      child: FadeTransition(
        opacity: time.drive(_open),
        child: SizeTransition(
          sizeFactor: time.drive(_open),
          child: _Crossing(crossed: leaving ? ReverseAnimation(time).drive(_crossed) : null, child: child),
        ),
      ),
    ),
  );
}

/// Tells the name inside a row that the row is being deleted.
class _Crossing extends InheritedWidget {
  const _Crossing({required this.crossed, required super.child});

  final Animation<double>? crossed;

  @override
  bool updateShouldNotify(_Crossing old) => old.crossed != crossed;
}

/// The name of a row in [AnimatedRows]. A pen line runs through it when the row is deleted.
///
/// A name on two lines gets two pen lines, so put it where its text style is the default one.
class CrossedOut extends StatelessWidget {
  const CrossedOut({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final crossed = context.dependOnInheritedWidgetOfExactType<_Crossing>()?.crossed;
    final style = DefaultTextStyle.of(context).style;
    final lineHeight = MediaQuery.textScalerOf(context).scale(style.fontSize ?? 14) * (style.height ?? 1.2);
    return Align(
      alignment: AlignmentDirectional.centerStart, // the line is as long as the name, not as the row
      heightFactor: 1,
      child: CustomPaint(
        foregroundPainter: crossed == null
            ? null
            : _PenPainter(crossed, Theme.of(context).colorScheme.onSurface, lineHeight, context.rightToLeft),
        child: child,
      ),
    );
  }
}

class _PenPainter extends CustomPainter {
  _PenPainter(this.drawn, this.color, this.lineHeight, this.fromRight) : super(repaint: drawn);

  final Animation<double> drawn;
  final Color color;
  final double lineHeight;
  final bool fromRight;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.mirror(size, fromRight);
    final lines = (size.height / lineHeight).round().clamp(1, 9);
    final pen = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < lines; i++) {
      final part = (drawn.value * lines - i).clamp(0.0, 1.0);
      if (part == 0) return;
      final y = size.height * (i + .55) / lines;
      canvas.drawLine(
        Offset(0, y + 1),
        Offset(size.width * part, y + 1 - 2 * part),
        pen,
      ); // by hand, not by ruler
    }
  }

  @override
  bool shouldRepaint(_PenPainter old) => old.color != color || old.drawn != drawn;
}
