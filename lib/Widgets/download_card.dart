import 'dart:math';
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../Providers/phone_ai.dart';
import '../theme.dart';
import 'common.dart';
import 'movement.dart';
import 'glyphs.dart';
import 'line_icon.dart';
import '../words.dart';

/// Offers the one-time download of the AI, and shows how far it is with a page that fills with ink. Shows nothing if nothing is
/// missing.
class DownloadCard extends StatefulWidget {
  const DownloadCard({super.key, required this.ai, required this.models, required this.reason});

  /// The small AI that reads documents and searches in them.
  DownloadCard.toRead(this.ai, {super.key})
    : models = (() => [if (!ai.has(PhoneModel.search)) PhoneModel.search]),
      reason = null;

  final PhoneAi ai;
  final List<PhoneModel> Function() models;
  final String? reason;

  @override
  State<DownloadCard> createState() => _DownloadCardState();
}

class _DownloadCardState extends State<DownloadCard> with Flash {
  /// What this card waits for while it is downloaded.
  List<PhoneModel> _wanted = const [];

  @override
  void initState() {
    super.initState();
    _follow();
  }

  @override
  void didUpdateWidget(DownloadCard old) {
    super.didUpdateWidget(old);
    if (old.ai == widget.ai) return;
    old.ai.removeListener(_watch);
    _follow();
  }

  void _follow() {
    widget.ai.addListener(_watch);
    _wanted = _loading();
  }

  @override
  void dispose() {
    widget.ai.removeListener(_watch);
    super.dispose();
  }

  List<PhoneModel> _loading() =>
      widget.ai.progress == null ? const [] : [...widget.models().where((m) => !widget.ai.has(m))];

  void _watch() {
    final before = _wanted;
    _wanted = _loading();
    // Not after a cancelled or broken download, even if the file of this card was already there.
    if (widget.ai.progress == null && before.isNotEmpty && before.every(widget.ai.has)) flash();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.ai,
    builder: (context, _) => Resize(
      child: SizedBox(width: double.infinity, child: _card(context)),
    ),
  );

  Widget? _card(BuildContext context) {
    final ai = widget.ai;
    final missing = missingBytes(ai, widget.models());
    final progress = ai.progress;
    final ready = missing == 0 && progress == null;
    if (!ai.known || (ready && !flashing)) return null;
    final title = Theme.of(context).textTheme.titleMedium;
    return ReadingWidth(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: Row(
          crossAxisAlignment: ready ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          children: [
            _InkPage(progress: progress, ready: ready),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: ready
                    ? [Text(context.words.aiReady, style: title)]
                    : progress == null
                    ? [
                        Text(widget.reason ?? context.words.aiReadReason, style: title),
                        Text(context.words.oneDownload(sizeText(missing))),
                        if (ai.problem != null)
                          Text(
                            context.words.say(ai.problem!),
                            style: TextStyle(color: Theme.of(context).colorScheme.error),
                          ),
                        const SizedBox(height: 8),
                        Pressing(
                          child: FilledButton.icon(
                            onPressed: () => ai.download(widget.models()),
                            icon: const LineIcon(Glyph.download),
                            label: Text(ai.problem == null ? context.words.download : context.words.tryAgain),
                          ),
                        ),
                      ]
                    : [
                        Text(
                          progress < 1
                              ? context.words.downloading((progress * 100).floor())
                              : context.words.checkingDownload,
                          style: title,
                        ),
                        const SizedBox(height: 4),
                        Text(context.words.keepOpen),
                        TextButton(onPressed: ai.cancelDownload, child: Text(context.words.cancel)),
                      ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A page that fills with ink during the download, and then shows a check.
class _InkPage extends StatefulWidget {
  const _InkPage({required this.progress, required this.ready});

  /// Null without a download.
  final double? progress;
  final bool ready;

  @override
  State<_InkPage> createState() => _InkPageState();
}

class _InkPageState extends State<_InkPage> with SingleTickerProviderStateMixin {
  late final _wave = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _run();
  }

  @override
  void didUpdateWidget(_InkPage old) {
    super.didUpdateWidget(old);
    _run();
  }

  void _run() {
    final moves = widget.progress != null && motion(context) != Duration.zero;
    if (moves == _wave.isAnimating) return;
    moves ? _wave.repeat() : _wave.stop();
  }

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: SizedBox(
          width: 60,
          height: 76,
          child: TweenAnimationBuilder(
            // The last tenth is for the check of the file, so that the wave can still be seen until then.
            tween: Tween(end: widget.ready ? 1.0 : (widget.progress ?? 0) * .9),
            duration: motion(context, 320),
            curve: Curves.easeOut,
            builder: (_, level, check) => CustomPaint(
              painter: InkPagePainter(
                level: level,
                wave: _wave,
                colors: colors,
                fromRight: context.rightToLeft,
              ),
              child: check,
            ),
            child: Swap(
              scale: true,
              child: widget.ready
                  ? LineIcon(
                      Glyph.check,
                      key: const ValueKey('ready'),
                      active: true,
                      fresh: true,
                      size: 44,
                      color: colors.onMarker,
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
  }
}

/// Paints a page with a cut corner and a few lines, and the ink in it.
class InkPagePainter extends CustomPainter {
  InkPagePainter({required this.level, required this.wave, required this.colors, this.fromRight = false})
    : super(repaint: wave);

  /// How full the page is, from 0 to 1.
  final double level;
  final Animation<double> wave;
  final ColorScheme colors;
  final bool fromRight;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.mirror(size, fromRight);
    const cut = 16.0;
    final page = Path()
      ..addPolygon([
        Offset.zero,
        Offset(size.width - cut, 0),
        Offset(size.width, cut),
        size.bottomRight(Offset.zero),
        size.bottomLeft(Offset.zero),
      ], true);
    canvas
      ..clipPath(page)
      ..drawPath(page, Paint()..color = colors.primaryContainer);
    // A full page has no lines: the check is there.
    _lines(canvas, size, colors.onPrimaryContainer.withValues(alpha: .35));
    if (level == 0) return;
    // Two waves, like in a bottle: a paler one behind, half a wave later and a little higher.
    canvas
      ..drawPath(_ink(size, behind: true), Paint()..color = colors.marker.withValues(alpha: .4))
      ..clipPath(_ink(size))
      ..drawPaint(Paint()..color = colors.marker);
    _lines(canvas, size, colors.onMarker.withValues(alpha: .45 * ((1 - level) * 10).clamp(0, 1)));
  }

  void _lines(Canvas canvas, Size size, Color color) {
    final pen = Paint()
      ..color = color
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (final (i, end) in const [.55, .8, .8, .6].indexed) {
      final y = 20.0 + 13 * i;
      canvas.drawLine(Offset(12, y), Offset(size.width * end, y), pen);
    }
  }

  Path _ink(Size size, {bool behind = false}) {
    // Flat when the page is empty or full.
    final height = lerpDouble(0, 3, (min(level, 1 - level) * 10).clamp(0, 1))!;
    final top = size.height * (1 - level) - (behind ? height : 0);
    final later = behind ? .5 : 0;
    final path = Path()..moveTo(0, size.height);
    for (var x = 0.0; x <= size.width; x += 3) {
      path.lineTo(x, top + height * sin(2 * pi * (x / size.width + wave.value + later)));
    }
    return path
      ..lineTo(size.width, size.height)
      ..close();
  }

  @override
  bool shouldRepaint(InkPagePainter old) => old.level != level || old.colors != colors;
}
