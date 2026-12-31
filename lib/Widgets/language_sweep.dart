import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../Providers/language.dart';
import '../theme.dart';
import '../words.dart';
import 'glyphs.dart';
import 'line_icon.dart';
import 'movement.dart';

/// Changes the language with one stroke of the marker: behind it, the page is already in the new language.
class LanguageSweep extends StatefulWidget {
  const LanguageSweep({super.key, required this.child});

  final Widget child;

  @override
  State<LanguageSweep> createState() => _LanguageSweepState();
}

class _LanguageSweepState extends State<LanguageSweep> with SingleTickerProviderStateMixin {
  final _page = GlobalKey();
  late final _time = AnimationController(vsync: this)..addStatusListener(_done);
  late final _smooth = CurvedAnimation(parent: _time, curve: Curves.easeInOutCubic);

  /// The page as it was before the change.
  ui.Image? _old;
  bool _fromRight = false;

  /// Runs [change], and sweeps in the reading direction of the language [code].
  void _sweep(String code, VoidCallback change) {
    final time = motion(context, 600);
    if (time != Duration.zero) {
      final page = _page.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      _drop();
      _old = page.toImageSync(pixelRatio: MediaQuery.devicePixelRatioOf(context));
      _fromRight = code == 'ar';
      _time
        ..duration = time
        ..forward(from: 0);
      setState(() {});
    }
    change();
  }

  void _done(AnimationStatus status) {
    if (status == AnimationStatus.completed) setState(_drop);
  }

  void _drop() {
    _old?.dispose();
    _old = null;
  }

  @override
  void dispose() {
    _smooth.dispose();
    _time.dispose();
    _drop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    textDirection: TextDirection.ltr,
    children: [
      RepaintBoundary(key: _page, child: widget.child),
      if (_old case final old?)
        // It takes the taps too: a button may just have moved to the other side.
        AbsorbPointer(
          child: CustomPaint(
            key: const ValueKey('sweep'),
            foregroundPainter: SweepPainter(
              _smooth,
              page: old,
              fromRight: _fromRight,
              color: Theme.of(context).colorScheme.marker,
            ),
            child: const SizedBox.expand(),
          ),
        ),
    ],
  );
}

/// Paints the old page where the stroke has not been yet, and the stroke.
class SweepPainter extends CustomPainter {
  SweepPainter(this.time, {required this.page, required this.fromRight, required this.color})
    : super(repaint: time);

  final Animation<double> time;
  final ui.Image page;
  final bool fromRight;
  final Color color;

  static const _wide = 44.0;

  /// How much further the stroke is at the top than at the bottom, like the slanted end of the logo.
  static double _slant(Size size) => size.height * .09;

  /// The front of the stroke at the bottom, counted from the side where it starts.
  double _front(Size size) => ui.lerpDouble(-_slant(size), size.width + _wide, time.value)!;

  Path _shape(Size size, double from, double to) {
    final slant = _slant(size);
    double x(double way) => fromRight ? size.width - way : way;
    return Path()..addPolygon([
      Offset(x(from + slant), 0),
      Offset(x(to + slant), 0),
      Offset(x(to), size.height),
      Offset(x(from), size.height),
    ], true);
  }

  /// Where the old page can still be seen.
  Path old(Size size) => _shape(size, _front(size) - _wide / 2, size.width * 3);

  @override
  void paint(Canvas canvas, Size size) {
    final front = _front(size);
    canvas
      ..save()
      ..clipPath(old(size))
      ..drawImageRect(
        page,
        Offset.zero & Size(page.width.toDouble(), page.height.toDouble()),
        Offset.zero & size,
        Paint(),
      )
      ..restore()
      ..drawPath(_shape(size, front - _wide, front), Paint()..color = color);
  }

  @override
  bool shouldRepaint(SweepPainter old) => old.page != page;
}

/// Both languages side by side, with a stroke below the one the app speaks now. A tap changes to the other.
class LanguageSwitch extends StatelessWidget {
  const LanguageSwitch({super.key});

  static const _names = {'ar': 'العربية', 'en': 'English'};

  @override
  Widget build(BuildContext context) {
    final now = Localizations.localeOf(context).languageCode == 'ar' ? 'ar' : 'en';
    final other = now == 'ar' ? 'en' : 'ar';
    final colors = Theme.of(context).colorScheme;
    void change() {
      final language = LanguageScope.of(context);
      if (language == null) return;
      final sweep = context.findAncestorStateOfType<_LanguageSweepState>();
      sweep == null ? language.choose(other) : sweep._sweep(other, () => language.choose(other));
    }

    return Semantics(
      button: true,
      label: context.words.language,
      value: _names[now],
      excludeSemantics: true,
      onTap: change,
      child: Material(
        type: MaterialType.transparency,
        child: Pressing(
          child: ListTile(
            leading: const LineIcon(Glyph.language),
            onTap: change,
            title: Wrap(
              spacing: 18,
              children: [
                for (final MapEntry(key: code, value: name) in _names.entries)
                  Chosen(
                    on: code == now,
                    fromRight: code == 'ar',
                    child: Text(
                      name,
                      style: TextStyle(color: code == now ? colors.onSurface : colors.onSurfaceVariant),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
