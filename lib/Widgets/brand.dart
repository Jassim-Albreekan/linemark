import 'dart:math';

import 'package:flutter/material.dart';

import '../app_name.dart';
import '../theme.dart';
import 'movement.dart';
import 'start_mark.dart';
import '../words.dart';

/// The page behind a screen. The picture is only for screens with little text.
class Paper extends StatelessWidget {
  const Paper({super.key, required this.child, this.showArt = true});

  final Widget child;

  /// Null while it is not known yet. At the start the line of the logo waits for the answer.
  final bool? showArt;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return ColoredBox(
      color: theme.scaffoldBackgroundColor,
      child: Stack(
        fit: StackFit.expand,
        children: [
          LayoutBuilder(
            builder: (context, box) {
              final wide = box.maxWidth > box.maxHeight;
              // On a small screen the text needs the whole page.
              final room = wide ? box.maxWidth / scale >= 800 : box.maxHeight / scale >= 620;
              // At the start the marked line is there first, and then the paper around it.
              final show = (showArt ?? false) && room && StartMark.landedOf(context);
              // The picture settles on the page, and leaves faster than it comes.
              return TweenAnimationBuilder(
                tween: Tween<double>(begin: 0, end: show ? 1 : 0),
                duration: motion(context, show ? 520 : 200),
                curve: Curves.easeOutCubic,
                builder: (_, shown, picture) => Opacity(
                  opacity: shown,
                  child: Transform.scale(
                    scale: 1.06 - .06 * shown,
                    alignment: context.rightToLeft ? Alignment.topLeft : Alignment.topRight,
                    child: picture,
                  ),
                ),
                // In Arabic the text stands on the other side.
                child: Transform.flip(
                  flipX: context.rightToLeft,
                  child: FittedBox(
                    fit: BoxFit.cover,
                    clipBehavior: Clip.hardEdge,
                    alignment: Alignment.topRight, // the marked sheet is there, and must not be cut off
                    child: SizedBox(
                      width: wide ? 1536 : 1024,
                      height: wide ? 1024 : 1536,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Image.asset(
                            'assets/images/${theme.brightness.name}_${wide ? 'landscape' : 'portrait'}.webp',
                            excludeFromSemantics: true,
                            gaplessPlayback: true,
                          ),
                          Positioned.fromRect(
                            rect: wide
                                ? Rect.fromCenter(center: const Offset(1283, 205), width: 203, height: 23)
                                : Rect.fromCenter(center: const Offset(769, 295), width: 152, height: 22),
                            child: Transform.rotate(
                              angle: -2 * pi / 180,
                              child: LineSpot(on: room ? showArt : false),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          child,
        ],
      ),
    );
  }
}

/// The icon and the name.
class AppTitle extends StatelessWidget {
  const AppTitle({super.key, this.size = 36});
  final double size;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Image.asset('assets/images/icon.png', width: size, height: size, excludeFromSemantics: true),
      const SizedBox(width: 12),
      Flexible(child: Text(appName, style: Theme.of(context).textTheme.titleLarge)),
    ],
  );
}

/// The pages before the app itself: sign-in and the email check. On wide screens the text stands beside the picture.
class BrandPage extends StatelessWidget {
  const BrandPage({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= wideFrom;
    return Scaffold(
      body: Paper(
        child: SafeArea(
          child: Align(
            alignment: wide ? const Alignment(-.6, 0) : Alignment.topCenter,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 32, 24, 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Appear(child: AppTitle(size: 44)),
                    // The title starts below the marked line of the picture.
                    SizedBox(height: wide ? 32 : max(32, min(size.height - 560, size.height * .2))),
                    Resize(
                      child: Appear(
                        key: ValueKey(title),
                        order: 1,
                        child: Text(title, style: Theme.of(context).textTheme.headlineMedium),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Appear(
                      order: 3,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// While the AI works, a marker moves over lines of text, as if it was reading.
class Working extends StatefulWidget {
  const Working({super.key});

  @override
  State<Working> createState() => _WorkingState();
}

class _WorkingState extends State<Working> with SingleTickerProviderStateMixin {
  late final _time = AnimationController(vsync: this, duration: const Duration(milliseconds: 3600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.disableAnimationsOf(context) ? _time.value = .3 : _time.repeat();
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: context.words.writing,
      child: RepaintBoundary(
        child: CustomPaint(
          size: const Size(200, 52),
          painter: _WorkingPainter(
            _time,
            line: colors.outline,
            marker: colors.marker,
            fromRight: context.rightToLeft,
          ),
        ),
      ),
    );
  }
}

class _WorkingPainter extends CustomPainter {
  _WorkingPainter(this.time, {required this.line, required this.marker, required this.fromRight})
    : super(repaint: time);

  final Animation<double> time;
  final Color line, marker;
  final bool fromRight;
  static const _widths = [1.0, .84, .56];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.mirror(size, fromRight);
    final at = time.value * _widths.length;
    for (final (i, width) in _widths.indexed) {
      final y = 8 + i * 18.0;
      final long = size.width * width;
      canvas.drawRRect(
        RRect.fromLTRBR(0, y - 3, long, y + 3, const Radius.circular(3)),
        Paint()..color = line,
      );
      if (at.floor() != i) continue;
      final part = Curves.easeInOutCubic.transform((at - i).clamp(0, 1));
      canvas.drawRRect(
        RRect.fromLTRBR(0, y - 7, long * part, y + 7, const Radius.circular(4)),
        Paint()..color = marker,
      );
    }
  }

  @override
  bool shouldRepaint(_WorkingPainter old) => old.line != line || old.marker != marker;
}
