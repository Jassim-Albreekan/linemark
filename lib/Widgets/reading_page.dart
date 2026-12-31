import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../Providers/paper_reader.dart';
import '../Providers/text_direction.dart';
import '../theme.dart';
import '../words.dart';
import 'line_icon.dart';
import 'marked_page.dart';

/// The photo of a page. It moves so that the word which is checked stands in the middle, with the marker on it.
class PaperPhoto extends StatelessWidget {
  const PaperPhoto({
    super.key,
    required this.image,
    required this.page,
    this.word,
    this.read,
    this.progress,
    this.onTap,
  });

  final ui.Image image;

  /// The number of the page, for screen readers.
  final int page;

  /// The word that is checked now.
  final ReadWord? word;

  /// What was read on this page.
  final ReadPage? read;

  /// How far the reader is, from 0 to 1. Null when it is done.
  final double? progress;

  final void Function(ReadWord word)? onTap;

  /// The word at a place of the page, or the nearest one.
  ReadWord? _at(Offset place) {
    double away(ReadWord w) {
      final x = max(0.0, max(w.box.left - place.dx, place.dx - w.box.right));
      final y = max(0.0, max(w.box.top - place.dy, place.dy - w.box.bottom));
      return x * x + 4 * y * y; // better in the same row
    }

    ReadWord? best;
    for (final w in read?.words ?? const <ReadWord>[]) {
      if (w.text.isNotEmpty && (best == null || away(w) < away(best))) best = w;
    }
    return best != null && away(best) < .01 ? best : null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final size = Size(image.width.toDouble(), image.height.toDouble()), word = this.word;
    return LayoutBuilder(
      builder: (context, box) {
        final view = box.biggest;
        final fit = min(view.width / size.width, view.height / size.height);
        final place = word == null
            ? Alignment.center.inscribe(size * fit, Offset.zero & view)
            : pageAround([word.box], size, view);
        return Semantics(
          image: true,
          label: context.words.page(page),
          child: ClipRect(
            child: TweenAnimationBuilder(
              tween: RectTween(end: place),
              duration: motion(context, 320),
              curve: Curves.easeInOutCubic,
              builder: (context, now, _) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTapUp: onTap == null
                    ? null
                    : (tap) {
                        final at = tap.localPosition - now!.topLeft;
                        final found = _at(Offset(at.dx / now.width, at.dy / now.height));
                        if (found != null) onTap!(found);
                      },
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned.fromRect(
                      rect: now!,
                      child: TweenAnimationBuilder(
                        key: ObjectKey(word),
                        tween: Tween(begin: 0.0, end: 1.0),
                        duration: motion(context, 350),
                        curve: Curves.easeOutCubic,
                        builder: (_, marked, _) => CustomPaint(
                          painter: PagePainter(
                            image: image,
                            boxes: [?word?.box],
                            marked: AlwaysStoppedAnimation(marked),
                            fromRight: word != null && directionOf(word.text) == TextDirection.rtl,
                          ),
                        ),
                      ),
                    ),
                    if (progress case final progress?)
                      Positioned.fromRect(
                        rect: now,
                        child: TweenAnimationBuilder(
                          tween: Tween(begin: 0.0, end: progress),
                          duration: motion(context, 300),
                          builder: (_, at, _) => CustomPaint(
                            painter: ReadingLine(
                              at,
                              [
                                for (final row in read?.rows ?? const <ReadRow>[])
                                  row.words.map((w) => w.box).reduce((a, b) => a.expandToInclude(b)),
                              ],
                              colors.marker,
                              Logo.pine,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The marker goes down the page as far as the reader is. When a page is done, its rows get a thin stroke.
class ReadingLine extends CustomPainter {
  const ReadingLine(this.at, this.rows, this.marker, this.ink);

  final double at;
  final List<Rect> rows;
  final Color marker, ink;

  @override
  void paint(Canvas canvas, Size size) {
    final y = at * size.height;
    final light = Rect.fromLTRB(0, max(0, y - .12 * size.height), size.width, y);
    if (!light.isEmpty) {
      canvas.drawRect(
        light,
        Paint()
          ..blendMode = BlendMode.multiply
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [marker.withValues(alpha: 0), marker.withValues(alpha: .7)],
          ).createShader(light),
      );
    }
    for (final row in rows) {
      canvas.drawRect(
        Rect.fromLTRB(
          row.left * size.width,
          row.bottom * size.height,
          row.right * size.width,
          row.bottom * size.height + 2,
        ),
        Paint()..color = marker,
      );
    }
    // Yellow alone cannot be seen well on paper.
    final line = Rect.fromLTRB(-4, y - 2, size.width + 4, y + 2);
    canvas
      ..drawRect(line, Paint()..color = marker)
      ..drawRect(Rect.fromLTRB(line.left, line.bottom, line.right, line.bottom + 1), Paint()..color = ink);
  }

  @override
  bool shouldRepaint(ReadingLine old) => old.at != at || old.rows.length != rows.length;
}

/// The text of a page, one row below the other as on the paper. A tap on a word chooses it.
class ReadText extends StatelessWidget {
  const ReadText({
    super.key,
    required this.read,
    required this.word,
    required this.onTap,
    required this.now,
    required this.done,
    required this.fading,
  });

  final ReadPage read;

  /// The word that is checked now.
  final ReadWord? word;
  final void Function(ReadWord word) onTap;

  /// Is given to the row of [word], so that it can be scrolled to.
  final Key now;

  /// The last word that was checked. Its marker fades while [fading] goes from 0 to 1.
  final ReadWord? done;
  final Animation<double> fading;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: fading,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final row in read.rows)
          if (row.words.any((w) => w.text.isNotEmpty || w == word))
            _Row(
              key: word != null && row.words.contains(word) ? now : ObjectKey(row),
              row: row,
              word: word,
              onTap: onTap,
              fading: row.words.contains(done) && fading.value < 1 ? (done!, 1 - fading.value) : null,
            ),
      ],
    ),
  );
}

class _Row extends StatefulWidget {
  const _Row({super.key, required this.row, required this.word, required this.onTap, required this.fading});

  final ReadRow row;
  final ReadWord? word;
  final void Function(ReadWord word) onTap;
  final (ReadWord, double)? fading;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  final _text = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final _Row(:row, :word, :onTap, :fading) = widget;
    final theme = Theme.of(context), colors = theme.colorScheme;
    final words = [
      for (final w in row.words)
        if (w.text.isNotEmpty) w,
    ];
    final text = words.map((w) => w.text).join(' ');
    TextStyle? style(ReadWord w) {
      if (w == word) return TextStyle(backgroundColor: colors.marker, color: colors.onMarker);
      if (fading case (final done, final left) when done == w) {
        return TextStyle(backgroundColor: colors.marker.withValues(alpha: .5 * left));
      }
      if (!w.open) return null;
      return TextStyle(
        decoration: TextDecoration.underline,
        decorationStyle: TextDecorationStyle.dotted,
        decorationColor: colors.accent,
        decorationThickness: 3,
      );
    }

    void tapped(Offset at) {
      final paragraph = _text.currentContext!.findRenderObject()! as RenderParagraph;
      final letter = paragraph.getPositionForOffset(paragraph.globalToLocal(at)).offset;
      var end = 0;
      for (final w in words) {
        end += w.text.length;
        if (letter <= end) return onTap(w);
        end++;
      }
      onTap(words.last);
    }

    return Semantics(
      button: true,
      onTap: words.isEmpty ? null : () => onTap(words.firstWhere((w) => w.open, orElse: () => words.first)),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTapUp: words.isEmpty ? null : (tap) => tapped(tap.globalPosition),
        child: Padding(
          padding: EdgeInsets.fromLTRB(24, row.newParagraph ? 14 : 4, 24, 4),
          child: Text.rich(
            TextSpan(
              children: [
                for (final (i, w) in words.indexed) ...[
                  if (i > 0) const TextSpan(text: ' '),
                  TextSpan(text: w.text, style: style(w)),
                ],
              ],
            ),
            key: _text,
            textDirection: directionOf(text),
            style: theme.textTheme.bodyLarge,
          ),
        ),
      ),
    );
  }
}

/// Asks about one word: right as it is, or corrected. An empty field removes it.
class WordBar extends StatefulWidget {
  const WordBar({super.key, required this.word, required this.onDone, required this.onLater});

  final ReadWord word;
  final void Function(String text) onDone;
  final VoidCallback onLater;

  @override
  State<WordBar> createState() => _WordBarState();
}

class _WordBarState extends State<WordBar> {
  late final _text = TextEditingController(text: widget.word.text);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ValueListenableBuilder(
          valueListenable: _text,
          builder: (context, value, _) => TextField(
            controller: _text,
            textDirection: directionOf(value.text),
            textInputAction: TextInputAction.done,
            autocorrect: false,
            style: Theme.of(context).textTheme.titleLarge,
            decoration: InputDecoration(labelText: context.words.comparePhoto),
            onSubmitted: widget.onDone,
          ),
        ),
        const SizedBox(height: 8),
        OverflowBar(
          alignment: MainAxisAlignment.end,
          spacing: 8,
          children: [
            Pressing(
              child: TextButton(onPressed: widget.onLater, child: Text(context.words.later)),
            ),
            Pressing(
              child: FilledButton(
                onPressed: () => widget.onDone(_text.text),
                child: ValueListenableBuilder(
                  valueListenable: _text,
                  builder: (context, value, _) =>
                      Text(value.text == widget.word.text ? context.words.wordRight : context.words.save),
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}
