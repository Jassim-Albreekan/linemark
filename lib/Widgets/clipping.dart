import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../Providers/message_model.dart';
import '../Providers/source_page.dart';
import '../Providers/text_direction.dart';
import '../app_name.dart';
import '../theme.dart';
import '../words.dart';
import 'marked_page.dart';

/// Always the same, so that a picture looks the same from every phone.
const clippingWidth = 380.0;

/// How deep the torn edge is.
const tornEdge = 9.0;

/// A source with what is known about its page.
class ClippingSource {
  const ClippingSource(this.citation, this.page, [this.image]);

  final Citation citation;
  final SourcePage page;

  /// The page itself. Null if it is not on this phone, or if the line was not found on it.
  final ui.Image? image;
}

/// The part of the page that a clipping shows, and where the whole page lies behind it.
({Size view, Rect lies}) cutOut(SourcePage source) {
  const width = clippingWidth - 2 * _side;
  final size = source.sizes[source.page - 1];
  final wanted = pageAround(source.boxes!, size, const Size(width, 1));
  final line = source.boxes!.reduce((a, b) => a.expandToInclude(b));
  // The line, and about two rows around it.
  final view = Size(width, (line.height * wanted.height + 72).clamp(96, 220).toDouble());
  return (view: view, lies: pageAround(source.boxes!, size, view));
}

const _side = 24.0;

/// The words of the language that a [text] is written in.
L10n wordsOf(String text) => isRtl(text) ? arabic : english;

final _paper = buildTheme();

/// An answer that was torn out of the chat, with its proof. It follows the language of the answer.
class Clipping extends StatelessWidget {
  const Clipping({
    super.key,
    required this.question,
    required this.answer,
    required this.sources,
    this.torn = const AlwaysStoppedAnimation(1),
  });

  /// Empty if nobody knows it any more.
  final String question;
  final String answer;
  final List<ClippingSource> sources;

  /// How far the lower edge is torn, from 0 to 1.
  final Animation<double> torn;

  static const shownSources = 3;

  @override
  Widget build(BuildContext context) {
    final words = wordsOf(answer), text = _paper.textTheme;
    final rtl = isRtl(answer);
    return Theme(
      data: _paper,
      // Not the text size of this phone: others see it too.
      child: MediaQuery.withNoTextScaling(
        child: Directionality(
          textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
          child: DefaultTextStyle(
            style: text.bodyLarge!.copyWith(fontFamily: 'Readex Pro', color: _paper.colorScheme.onSurface),
            child: SizedBox(
              width: clippingWidth,
              child: ClipPath(
                clipper: TornEdge(torn, fromRight: rtl),
                child: ColoredBox(
                  color: _paper.colorScheme.surface,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(_side, 22, _side, 18 + tornEdge),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (question.isNotEmpty) ...[
                          Text(question, textDirection: directionOf(question), style: text.bodyMedium),
                          const SizedBox(height: 10),
                        ],
                        Text.rich(_marked(), style: const TextStyle(fontSize: 18, height: 1.55)),
                        for (final source in sources.take(shownSources)) ...[
                          const SizedBox(height: 20),
                          _Proof(source, words),
                        ],
                        if (sources.length > shownSources) ...[
                          const SizedBox(height: 12),
                          Text(words.andMoreSources(sources.length - shownSources), style: text.bodyMedium),
                        ],
                        const SizedBox(height: 22),
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Image.asset('assets/images/icon.png', width: 20, excludeFromSemantics: true),
                              const SizedBox(width: 6),
                              Text(appName, style: text.bodySmall!.copyWith(fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The numbers of the sources stand on the marker, as in the chat.
  TextSpan _marked() {
    final numbers = {for (final s in sources) '[${s.citation.number}]'};
    final colors = _paper.colorScheme;
    final spans = <TextSpan>[];
    answer.splitMapJoin(
      RegExp(r'\[\d+\]'),
      onMatch: (m) {
        spans.add(
          TextSpan(
            text: m[0],
            style: numbers.contains(m[0])
                ? TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colors.onMarker,
                    backgroundColor: colors.marker,
                  )
                : null,
          ),
        );
        return '';
      },
      onNonMatch: (text) {
        spans.add(TextSpan(text: text));
        return '';
      },
    );
    return TextSpan(children: spans);
  }
}

/// One source: the real line, or its sentence, and where it stands.
class _Proof extends StatelessWidget {
  const _Proof(this.source, this.words);

  final ClippingSource source;
  final L10n words;

  @override
  Widget build(BuildContext context) {
    final ClippingSource(citation: c, :page, :image) = source;
    final theme = Theme.of(context), colors = theme.colorScheme;
    final small = theme.textTheme.bodyMedium!, where = c.page == null ? c.heading : words.page(c.page!);
    final about = small.copyWith(fontWeight: FontWeight.w600, color: colors.onSurface);
    Widget line(String text, TextStyle style, {int lines = 2}) => Text(
      text,
      textDirection: directionOf(text),
      textAlign: context.startSide,
      maxLines: lines,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (image != null)
          _line(image)
        else if (c.quote.isNotEmpty)
          Text(
            c.quote,
            textDirection: directionOf(c.quote),
            textAlign: context.startSide,
            style: TextStyle(fontSize: 15, height: 1.6, backgroundColor: colors.marker),
          ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
              decoration: BoxDecoration(color: colors.marker, borderRadius: BorderRadius.circular(6)),
              child: Text(
                '${c.number}',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: colors.onMarker),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (c.url case final url?) ...[
                    line(url.host, about, lines: 1),
                    line(c.documentName, small),
                    line('$url', theme.textTheme.bodySmall!),
                  ] else ...[
                    line(c.documentName, about),
                    if (where != null) line(where, small),
                  ],
                  if (page.unsure) line(words.readFromPhoto, small.copyWith(color: colors.error)),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _line(ui.Image image) {
    final (:view, :lies) = cutOut(source.page);
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox.fromSize(
        size: view,
        child: Stack(
          children: [
            Positioned.fromRect(
              rect: lies,
              child: CustomPaint(
                painter: PagePainter(
                  image: image,
                  boxes: source.page.boxes!,
                  marked: const AlwaysStoppedAnimation(1),
                  fromRight: isRtl(source.citation.quote),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Paper with a cut corner, like the logo, and a lower edge that was torn by hand.
class TornEdge extends CustomClipper<Path> {
  TornEdge(this.torn, {required this.fromRight}) : super(reclip: torn);

  final Animation<double> torn;
  final bool fromRight;

  @override
  Path getClip(Size size) {
    final Size(width: w, height: h) = size;
    const cut = 16.0, step = 7.0;
    final tear = Random(4); // the same edge each time
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(w - cut, 0)
      ..lineTo(w, cut)
      ..lineTo(w, h);
    final count = (w / step).ceil();
    for (var i = 0; i <= count; i++) {
      final x = max(0.0, w - i * step + (i == 0 || i == count ? 0 : tear.nextDouble() * 4 - 2));
      // It goes from one side to the other, where the hand pulls.
      final way = fromRight ? 1 - x / w : x / w;
      final done = ((torn.value * 1.25 - way) / .25).clamp(0.0, 1.0);
      final deep = i.isEven ? tear.nextDouble() * .45 : .55 + tear.nextDouble() * .45;
      path.lineTo(x, h - done * deep * tornEdge);
    }
    return path
      ..lineTo(0, 0)
      ..close();
  }

  @override
  bool shouldReclip(TornEdge old) => old.torn != torn || old.fromRight != fromRight;
}

/// The same as text, with every source.
String clippingText({
  required String question,
  required String answer,
  required List<ClippingSource> sources,
}) {
  final words = wordsOf(answer);
  return [
    if (question.isNotEmpty) question,
    answer,
    if (sources.isNotEmpty) words.sources,
    for (final ClippingSource(citation: c, :page) in sources)
      [
        '[${c.number}] ${c.documentName}${c.page == null ? '' : ', ${words.page(c.page!)}'}',
        if (c.url case final url?) '$url' else if (c.quote.isNotEmpty) '“${c.quote}”',
        if (page.unsure) words.readFromPhoto,
      ].join('\n'),
    appName,
  ].join('\n\n');
}
