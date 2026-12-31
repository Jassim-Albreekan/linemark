import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/material.dart';

import '../theme.dart';
import 'glyphs.dart';

enum _Finger { off, down, scrolls }

/// Tells every [LineIcon] in [child] when a finger is on it. Put it around the whole button.
class Pressing extends StatefulWidget {
  const Pressing({super.key, this.enabled = true, required this.child});

  /// Whether the button does anything.
  final bool enabled;
  final Widget child;

  @override
  State<Pressing> createState() => _PressingState();
}

class _PressingState extends State<Pressing> {
  var _finger = _Finger.off;
  var _from = Offset.zero;

  /// How often a finger came. A short tap can be over before the next picture, and this tells that there was one.
  var _touches = 0;

  void _set(_Finger finger) => _finger == finger ? null : setState(() => _finger = finger);

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (e) {
      _from = e.position;
      if (widget.enabled) _touches++;
      _set(_Finger.down);
    },
    onPointerMove: (e) {
      if (_finger == _Finger.down && (e.position - _from).distance > kTouchSlop) _set(_Finger.scrolls);
    },
    onPointerUp: (_) => _set(_Finger.off),
    onPointerCancel: (_) => _set(_Finger.scrolls),
    child: _Touch(finger: widget.enabled ? _finger : _Finger.off, touches: _touches, child: widget.child),
  );
}

class _Touch extends InheritedWidget {
  const _Touch({required this.finger, required this.touches, required super.child});

  final _Finger finger;
  final int touches;

  @override
  bool updateShouldNotify(_Touch old) => old.finger != finger || old.touches != touches;
}

/// Knows whether something that a button opened is still open, such as a sheet or a question.
class WhileOpen extends StatefulWidget {
  const WhileOpen({super.key, required this.builder});

  /// Builds the button. Put everything that it does into `during`: until that ends, `open` is true.
  final Widget Function(
    BuildContext context,
    bool open,
    Future<void> Function(Future<void> Function()) during,
  )
  builder;

  @override
  State<WhileOpen> createState() => _WhileOpenState();
}

class _WhileOpenState extends State<WhileOpen> {
  bool _open = false;

  Future<void> _during(Future<void> Function() action) async {
    setState(() => _open = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _open = false);
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _open, _during);
}

/// One of the app's own icons. It changes smoothly to its second shape while it is [active].
///
/// Inside a [Pressing] a tap also shows the second shape for a moment.
class LineIcon extends StatefulWidget {
  const LineIcon(
    this.glyph, {
    super.key,
    this.active = false,
    this.fresh = false,
    this.size,
    this.color,
    this.label,
  });

  final Glyph glyph;
  final bool active;

  /// Whether an icon that is new and [active] plays, instead of being there at once. Only read once.
  final bool fresh;

  /// By default like the icons around it.
  final double? size;
  final Color? color;

  /// What a screen reader says. Not needed in a button, which has its own words.
  final String? label;

  @override
  State<LineIcon> createState() => _LineIconState();
}

class _LineIconState extends State<LineIcon> with SingleTickerProviderStateMixin {
  late final _time = AnimationController(vsync: this, value: widget.active && !widget.fresh ? 1 : 0)
    ..addStatusListener(_arrived);
  late final _smooth = CurvedAnimation(parent: _time, curve: Curves.easeInOutCubic);
  var _finger = _Finger.off;
  int? _touches;

  /// Whether only a tap has turned it on. Then it plays to the end before it goes back.
  var _tapped = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _time
      ..duration = motion(context, 380)
      ..reverseDuration = motion(context, 260);
    final touch = context.dependOnInheritedWidgetOfExactType<_Touch>();
    final still = _time.duration == Duration.zero;
    _finger = still ? _Finger.off : touch?.finger ?? _Finger.off;
    final again = _touches != null && touch != null && touch.touches > _touches!;
    _touches = touch?.touches;
    if (again && !still && _finger != _Finger.scrolls) _tapped = true;
    _aim();
  }

  @override
  void didUpdateWidget(LineIcon old) {
    super.didUpdateWidget(old);
    if (old.active == widget.active) return;
    if (old.active) _tapped = false; // the tap turned it off
    _aim();
  }

  void _aim() {
    if (_finger == _Finger.scrolls) _tapped = false;
    if (widget.active || _tapped || _finger == _Finger.down) {
      if (!_time.isCompleted) _time.forward();
      _arrived(_time.status);
    } else if (!_time.isDismissed) {
      _time.reverse();
    }
  }

  void _arrived(AnimationStatus status) {
    if (status != AnimationStatus.completed || _finger == _Finger.down) return;
    _tapped = false;
    if (!widget.active) _time.reverse();
  }

  @override
  void dispose() {
    _smooth.dispose();
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final around = IconTheme.of(context);
    final colors = Theme.of(context).colorScheme;
    final ink = widget.color ?? around.color ?? colors.primary;
    return Semantics(
      label: widget.label,
      child: CustomPaint(
        size: Size.square(widget.size ?? around.size ?? 24),
        painter: GlyphPainter(
          widget.glyph,
          _smooth,
          ink: ink.withValues(alpha: ink.a * (around.opacity ?? 1)),
          marker: colors.marker,
          onMarker: colors.onMarker,
          mirrored: context.rightToLeft,
        ),
      ),
    );
  }
}
