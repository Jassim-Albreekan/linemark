import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../theme.dart';

/// The start of the app: the yellow line leaves the logo and becomes a line on the first page.
///
/// It continues the start picture of Android, which shows the same logo at the same place. It only happens once, takes
/// no taps, and the page below works at once. A page offers the line a place with [LineSpot].
class StartMark extends StatefulWidget {
  const StartMark({super.key, required this.ready, required this.child});

  /// Whether [child] is the first real page. Until then the logo stands still.
  final bool ready;
  final Widget child;

  /// Whether the line is on the page, so that the page can now show what belongs to it. True on all later pages.
  static bool landedOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Landed>()?.landed ?? true;

  @override
  State<StartMark> createState() => _StartMarkState();
}

class _Landed extends InheritedWidget {
  const _Landed({required this.landed, required super.child});

  final bool landed;

  @override
  bool updateShouldNotify(_Landed old) => old.landed != landed;
}

class _StartMarkState extends State<StartMark> with SingleTickerProviderStateMixin {
  static const _length = 940, _landing = 420 / _length;

  /// How long the page may think about where the line goes, in milliseconds.
  static const _patience = 1500;

  final _time = ValueNotifier<double>(0);
  late final Ticker _ticker;
  var _last = Duration.zero;
  double _waited = 0;
  final _page = GlobalKey();
  final _spots = <_LineSpotState>{};
  bool _started = false, _landed = false, _over = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
    _prepare();
  }

  @override
  void didUpdateWidget(StartMark old) {
    super.didUpdateWidget(old);
    _prepare();
  }

  void _prepare() {
    if (!widget.ready || _started) return;
    if (!_ticker.isActive) _ticker.start();
    _startSoon();
  }

  /// After this picture, because all places of a page are only known when it is built.
  void _startSoon() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || !widget.ready) return;
    if (_spots.any((s) => s.widget.on ?? false) || !_spots.any((s) => s.widget.on == null)) _start();
  });

  void _start() {
    if (_started) return;
    _started = true;
    // A marked line is a better place than an edge.
    final free = _spots.where((s) => s.widget.on ?? false);
    _spot = free.where((s) => !s.widget.edge).firstOrNull ?? free.firstOrNull;
  }

  void _tick(Duration now) {
    // The app is busy at its start. A long picture counts as a short one, or the line would jump.
    final step = min((now - _last).inMicroseconds / 1000, 50);
    _last = now;
    if (!_started) {
      _waited += step;
      if (_waited >= _patience) _start();
      return;
    }
    _time.value = min(_time.value + step / _length, 1);
    final landed = _time.value >= _landing, over = _time.value == 1;
    if (over) _ticker.stop();
    if (landed == _landed && over == _over) return;
    setState(() {
      _landed = landed;
      _over = over;
    });
  }

  _LineSpotState? _spot;
  List<Offset>? _place;

  /// Where the line goes. The page can still move, or go away. Then the line keeps to the last place.
  List<Offset>? _goal() => _place = _spot?._corners(_page.currentContext?.findRenderObject()) ?? _place;

  @override
  void dispose() {
    _ticker.dispose();
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = widget.ready && motion(context) == Duration.zero;
    return Stack(
      key: _page,
      fit: StackFit.expand,
      children: [
        _Landed(landed: _landed || still, child: widget.child),
        if (!_over && !still)
          IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: StartPainter(_time, goal: _goal, marker: Theme.of(context).colorScheme.marker),
              ),
            ),
          ),
      ],
    );
  }
}

/// A place where the line of the logo can land. See [StartMark].
class LineSpot extends StatefulWidget {
  const LineSpot({super.key, required this.on, this.edge = false, this.child});

  /// Whether the line can come here. Null while it is not known yet.
  final bool? on;

  /// Whether it becomes the top edge of [child], and not the whole box.
  final bool edge;
  final Widget? child;

  @override
  State<LineSpot> createState() => _LineSpotState();
}

class _LineSpotState extends State<LineSpot> {
  late final _start = context.findAncestorStateOfType<_StartMarkState>();

  @override
  void initState() {
    super.initState();
    _offer();
  }

  @override
  void didUpdateWidget(LineSpot old) {
    super.didUpdateWidget(old);
    if (old.on != widget.on) _offer();
  }

  void _offer() {
    _start?._spots.add(this);
    _start?._startSoon();
  }

  // Not only in dispose: the line is painted once more between the two, and this box is gone by then.
  @override
  void deactivate() {
    final start = _start;
    start?._spots.remove(this);
    if (start?._spot == this) start?._spot = null;
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    _offer();
  }

  List<Offset>? _corners(RenderObject? page) {
    final box = context.findRenderObject();
    if (page == null || box is! RenderBox || !box.attached || !box.hasSize) return null;
    // The straight part between the round corners of the box.
    final line = widget.edge ? Rect.fromLTRB(28, 0, box.size.width - 28, 2) : Offset.zero & box.size;
    final way = box.getTransformTo(page);
    return [
      for (final corner in [line.topLeft, line.topRight, line.bottomRight, line.bottomLeft])
        MatrixUtils.transformPoint(way, corner),
    ];
  }

  @override
  Widget build(BuildContext context) => widget.child ?? const SizedBox.expand();
}

/// Paints the logo, and then its yellow line on the way to the page.
class StartPainter extends CustomPainter {
  StartPainter(this.time, {required this.goal, required this.marker}) : super(repaint: time);

  final ValueListenable<double> time;
  final List<Offset>? Function() goal;
  final Color marker;

  // The logo around the middle of the screen. The start picture in android/app/src/main/res/drawable/start_mark.xml
  // has the same numbers, plus 144.
  static const radius = 80;
  static const stem = [
    Offset(-47.8, -51.1),
    Offset(-28.3, -51.1),
    Offset(-16.1, -38.3),
    Offset(-16.1, 26.7),
    Offset(-47.2, 26.7),
  ];

  /// The yellow line, from the top left, clockwise.
  static const foot = [Offset(-47.2, 26.7), Offset(48.3, 26.7), Offset(36.1, 51.1), Offset(-47.2, 51.1)];

  static const _logoFades = Interval(0, 180 / _StartMarkState._length);
  // The right end goes first, so the line gets longer, like one that is just drawn.
  static const _right = Interval(0, _StartMarkState._landing * .85, curve: Curves.easeInOutCubic);
  static const _left = Interval(
    _StartMarkState._landing * .15,
    _StartMarkState._landing,
    curve: Curves.easeInOutCubic,
  );
  static const _lineFades = Interval(.72, 1);

  /// The four corners of the line now, on a page of [size].
  List<Offset> line(Size size) {
    final from = [for (final p in foot) p + size.center(Offset.zero)];
    if (time.value == 0) return from;
    final to = goal() ?? [from[1], from[1], from[2], from[2]];
    return [
      for (var i = 0; i < 4; i++)
        Offset.lerp(from[i], to[i], (i == 1 || i == 2 ? _right : _left).transform(time.value))!,
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.center(Offset.zero);
    final logo = 1 - _logoFades.transform(time.value);
    if (logo > 0) {
      canvas
        ..drawCircle(middle, radius.toDouble(), Paint()..color = Logo.pine.withValues(alpha: logo))
        ..drawPath(
          Path()..addPolygon([for (final p in stem) p + middle], true),
          Paint()..color = Logo.paper.withValues(alpha: logo),
        );
    }
    canvas.drawPath(
      Path()..addPolygon(line(size), true),
      Paint()
        ..color = Color.lerp(
          Logo.line,
          marker,
          _left.transform(time.value),
        )!.withValues(alpha: 1 - _lineFades.transform(time.value)),
    );
  }

  @override
  bool shouldRepaint(StartPainter old) => old.marker != marker;
}
