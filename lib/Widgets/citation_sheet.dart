import 'dart:math';
import 'dart:ui' as ui show Image;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../Pages/pages_screen.dart';
import '../Providers/api_exception.dart';
import '../Providers/message_model.dart';
import '../Providers/source_page.dart';
import '../Providers/text_direction.dart';
import '../theme.dart';
import 'brand.dart';
import 'common.dart';
import 'glyphs.dart';
import 'line_icon.dart';
import 'marked_page.dart';
import 'movement.dart';
import '../words.dart';

/// Shows the document and the exact line behind a citation: on the real page if the file is on this phone, or in its
/// text.
///
/// The tapped number flies to the quoted sentences and becomes the marker that runs over them.
class CitationSheet extends StatefulWidget {
  const CitationSheet({
    super.key,
    required this.citation,
    required this.loadPassage,
    this.loadPage,
    this.choose,
    this.from,
  });

  final Citation citation;
  final Future<String> Function(String chunkId) loadPassage;

  /// Finds the real page.
  final Future<SourcePage> Function()? loadPage;

  /// Lets the user choose the file again, if it is not on this phone.
  final Future<void> Function()? choose;

  /// Where on the screen the number was tapped. Without it nothing flies.
  final Offset? from;

  @override
  State<CitationSheet> createState() => _CitationSheetState();
}

class _CitationSheetState extends State<CitationSheet> {
  late final Future<String> _passage = widget.loadPassage(widget.citation.chunkId);

  /// Null for Word and text files, which have no pages.
  late Future<SourcePage?>? _page = widget.citation.page == null || widget.loadPage == null ? null : _find();
  late final Duration _opened;

  /// Whether the user wants to see the text instead of the page.
  bool _asText = false;

  /// Whether a number still flies. Later the reader already looks at the page, and a number from nowhere would only
  /// disturb.
  bool _early = true;

  @override
  void initState() {
    super.initState();
    _opened = SchedulerBinding.instance.currentFrameTimeStamp;
  }

  Future<SourcePage?> _find() async {
    try {
      return await widget.loadPage!();
    } on Exception {
      return null; // a damaged file. The text is there
    }
  }

  Future<void> _choose() => tryOrTell(context, () async {
    await widget.choose!();
    if (!mounted) return;
    setState(() {
      _page = _find();
    });
  });

  void _show({required bool text}) => setState(() {
    _asText = text;
    _early = false;
  });

  @override
  Widget build(BuildContext context) {
    final c = widget.citation, words = context.words;
    final text = Theme.of(context).textTheme;
    final bar = MediaQuery.viewPaddingOf(context).bottom;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.95,
      builder: (context, scroll) => LayoutBuilder(
        builder: (context, sheet) => ListView(
          controller: scroll,
          padding: EdgeInsets.fromLTRB(24, 0, 24, 32 + bar),
          children: [
            Text(
              c.documentName,
              textDirection: directionOf(c.documentName),
              textAlign: context.startSide,
              style: text.titleLarge,
            ),
            if (c.page != null)
              Text(words.page(c.page!), style: text.bodyMedium)
            else if (c.heading != null)
              Text(
                c.heading!,
                textDirection: directionOf(c.heading!),
                textAlign: context.startSide,
                style: text.bodyMedium,
              ),
            FutureBuilder(
              future: _page,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.only(top: 48),
                    child: Center(child: Working()),
                  );
                }
                final source = snapshot.data;
                final hasPage = source?.path != null;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (hasPage) _PageOrText(text: _asText, onChange: _show) else const Divider(height: 32),
                    if (source?.unsure ?? false) _Note(words.readFromPhoto, warning: true),
                    if (hasPage && !_asText) ...[
                      if (source!.boxes == null) _Note(words.lineNotFound),
                      // Pulling the sheet up shows more of the page. The button below it is always there.
                      _realPage(
                        source,
                        (sheet.maxHeight - (source.unsure ? 290 : 230) - bar).clamp(180, 900),
                      ),
                    ] else
                      _passageText(),
                    if (source != null && !hasPage) ...[
                      const SizedBox(height: 16),
                      _Note(source.paper ? words.scanNotHere : words.pagesNotHere),
                      if (!source.paper && widget.choose != null)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Pressing(
                            child: OutlinedButton.icon(
                              onPressed: _choose,
                              icon: const LineIcon(Glyph.upload),
                              label: Text(words.chooseFile),
                            ),
                          ),
                        ),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _realPage(SourcePage source, double height) => LayoutBuilder(
    builder: (context, box) {
      final view = Size(box.maxWidth, height), size = source.sizes[source.page - 1];
      final lies = pageAround(source.boxes ?? const [], size, view);
      return PageImage(
        path: source.path!,
        page: source.page,
        width: (lies.width * MediaQuery.devicePixelRatioOf(context)).clamp(1, 2200).round(),
        builder: (context, image) {
          if (image == null) {
            return Container(
              height: height,
              decoration: BoxDecoration(color: pagePaper, borderRadius: BorderRadius.circular(12)),
            );
          }
          final late = SchedulerBinding.instance.currentFrameTimeStamp - _opened;
          return LineView(
            image: image,
            source: source,
            citation: widget.citation,
            view: view,
            lies: lies,
            from: _early && late < const Duration(milliseconds: 900) ? widget.from : null,
            animate: _early,
          );
        },
      );
    },
  );

  Widget _passageText() => FutureBuilder(
    future: _passage,
    builder: (context, snapshot) {
      final c = widget.citation;
      _Passage passage(String text) {
        final opening = _early && ModalRoute.of(context)?.animation?.status == AnimationStatus.forward;
        return _Passage(text: text, quote: c.quote, number: c.number, from: opening ? widget.from : null);
      }

      if (snapshot.hasError) {
        final e = snapshot.error;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            passage(c.quote),
            const SizedBox(height: 12),
            Text(
              e is ApiException && e.code == 'not_found'
                  ? context.words.documentDeletedQuote
                  : context.words.passageNotLoaded,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        );
      }
      if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
      return passage(snapshot.data!);
    },
  );
}

/// A sentence about the source.
class _Note extends StatelessWidget {
  const _Note(this.text, {this.warning = false});

  final String text;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!warning) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(text, style: theme.textTheme.bodyMedium),
      );
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      color: theme.colorScheme.marker,
      child: Text(text, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onMarker)),
    );
  }
}

/// Changes between the real page and its text.
class _PageOrText extends StatelessWidget {
  const _PageOrText({required this.text, required this.onChange});

  final bool text;
  final void Function({required bool text}) onChange;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Widget choice(Glyph glyph, String name, bool on, VoidCallback onTap) => Semantics(
      selected: on,
      child: Pressing(
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: on ? null : onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LineIcon(glyph, active: on),
                  const SizedBox(width: 8),
                  Chosen(
                    on: on,
                    child: Text(
                      name,
                      style: TextStyle(color: on ? colors.onSurface : colors.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Wrap(
        spacing: 12,
        children: [
          choice(Glyph.page, context.words.pageView, !text, () => onChange(text: false)),
          choice(Glyph.text, context.words.textView, text, () => onChange(text: true)),
        ],
      ),
    );
  }
}

/// The part of the real page with the quoted line. The number lands there and becomes the marker. A tap opens all
/// pages.
class LineView extends StatefulWidget {
  const LineView({
    super.key,
    required this.image,
    required this.source,
    required this.citation,
    required this.view,
    required this.lies,
    required this.from,
    required this.animate,
  });

  final ui.Image image;
  final SourcePage source;
  final Citation citation;
  final Size view;

  /// Where the whole page lies behind the [view].
  final Rect lies;

  /// Where the number comes from, if it flies. Only read once.
  final Offset? from;

  /// Whether the line is marked in front of the reader. Only read once.
  final bool animate;

  @override
  State<LineView> createState() => _LineViewState();
}

class _LineViewState extends State<LineView> with SingleTickerProviderStateMixin, PlayOnce {
  final _window = GlobalKey();
  late final _boxes = widget.source.boxes ?? const <Rect>[];
  late final _rtl = directionOf(widget.citation.quote) == TextDirection.rtl;
  late final _from = _boxes.isEmpty ? null : widget.from;
  late final int _wait = _from == null ? 300 : 400;
  late final _words = RegExp(r'\S+').allMatches(widget.citation.quote).length;

  @override
  late final bool animate = widget.animate && _boxes.isNotEmpty;
  @override
  int get length => _wait + min(300 + 35 * _words, 800);
  @override
  Curve get curve => Curves.linear;

  late final _flight = CurveTween(curve: Interval(0, _wait / length)).animate(played);
  late final _marked = CurveTween(
    curve: Interval(_wait / length, 1, curve: Curves.easeInOut),
  ).animate(played);

  /// The beginning of the line, about as wide as a short word.
  Rect? _firstWord(RenderObject? page) {
    final window = _window.currentContext?.findRenderObject();
    if (window == null || !window.attached) return null;
    final b = _boxes.first, lies = widget.lies;
    final row = Rect.fromLTRB(
      b.left * lies.width,
      b.top * lies.height,
      b.right * lies.width,
      b.bottom * lies.height,
    ).shift(lies.topLeft);
    final wide = min(row.width, row.height * 1.4);
    final word = Rect.fromLTWH(_rtl ? row.right - wide : row.left, row.top, wide, row.height);
    return MatrixUtils.transformRect(window.getTransformTo(page), word);
  }

  void _open() {
    final box = _window.currentContext!.findRenderObject()! as RenderBox;
    final at = box.localToGlobal(Offset.zero);
    Navigator.of(context).push(
      PagesScreen.route(
        source: widget.source,
        citation: widget.citation,
        first: widget.image.clone(),
        window: at & box.size,
        lies: widget.lies.shift(at),
        time: motion(context, 320),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Flying(
        on: animate && _from != null,
        flight: _flight,
        painter: (overlay) => NumberPainter(
          flight: _flight,
          number: widget.citation.number,
          from: _from!,
          to: _firstWord,
          overlay: overlay,
          colors: Theme.of(context).colorScheme,
          font: Theme.of(context).textTheme.bodyMedium?.fontFamily,
        ),
        child: Semantics(
          image: true,
          label: '${context.words.page(widget.source.page)}: ${widget.citation.quote}',
          child: GestureDetector(
            onTap: _open,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox.fromSize(
                key: _window,
                size: widget.view,
                child: ColoredBox(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: Stack(
                    children: [
                      Positioned.fromRect(
                        rect: widget.lies,
                        child: RepaintBoundary(
                          child: CustomPaint(
                            painter: PagePainter(
                              image: widget.image,
                              boxes: _boxes,
                              marked: _marked,
                              fromRight: _rtl,
                            ),
                          ),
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
      Pressing(
        child: TextButton.icon(
          onPressed: _open,
          icon: const LineIcon(Glyph.page),
          label: Text(context.words.openWholePage),
        ),
      ),
    ],
  );
}

/// The passage. It scrolls to the quote, and then the marker runs over it.
class _Passage extends StatefulWidget {
  const _Passage({required this.text, required this.quote, required this.number, this.from});

  final String text, quote;
  final int number;

  /// Where the number comes from, if it flies. Only read once.
  final Offset? from;

  @override
  State<_Passage> createState() => _PassageState();
}

class _PassageState extends State<_Passage> with SingleTickerProviderStateMixin, PlayOnce {
  final _key = GlobalKey();
  late final _at = widget.quote.isEmpty ? -1 : widget.text.indexOf(widget.quote);
  late final _words = RegExp(r'\s*\S+\s*').allMatches(widget.quote).map((m) => m[0]!).toList();

  @override
  bool get animate => _at >= 0;
  late final _from = _at < 0 || _words.isEmpty ? null : widget.from;

  /// Until the sheet is open, or until the number is there.
  late final _wait = _from == null ? 300 : 400;
  @override
  int get length => _wait + min(300 + 35 * _words.length, 800);
  @override
  Curve get curve => Curves.linear;

  late final _flight = CurveTween(curve: Interval(0, _wait / length)).animate(played);
  late final _marked = CurveTween(
    curve: Interval(_wait / length, 1, curve: Curves.easeInOut),
  ).animate(played);

  @override
  void initState() {
    super.initState();
    if (_at >= 0) WidgetsBinding.instance.addPostFrameCallback((_) => _showQuote());
  }

  /// The text as it is drawn, which knows where each word is.
  RenderEditable? get _lines {
    final text = _key.currentState;
    if (text is! TextSelectionGestureDetectorBuilderDelegate) return null;
    return (text as TextSelectionGestureDetectorBuilderDelegate).editableTextKey.currentState?.renderEditable;
  }

  List<TextBox> _boxes(RenderEditable lines, String part) =>
      lines.getBoxesForSelection(TextSelection(baseOffset: _at, extentOffset: _at + part.length));

  Rect? _firstWord(RenderObject? page) {
    final lines = _lines;
    if (lines == null || !lines.attached) return null;
    final box = _boxes(lines, _words.first.trimRight()).firstOrNull?.toRect();
    return box == null ? null : MatrixUtils.transformRect(lines.getTransformTo(page), box);
  }

  /// Scrolls, but only as far as needed.
  void _showQuote() {
    final lines = _lines;
    if (lines == null) return;
    final boxes = _boxes(lines, widget.quote);
    if (boxes.isEmpty) return;
    final quote = boxes.map((b) => b.toRect()).reduce((a, b) => a.expandToInclude(b));
    lines.showOnScreen(
      rect: Rect.fromLTRB(quote.left, quote.top - 48, quote.right, quote.bottom + 48),
      duration: motion(context, 280),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) => Flying(
    on: _from != null,
    flight: _flight,
    painter: (overlay) => NumberPainter(
      flight: _flight,
      number: widget.number,
      from: _from!,
      to: _firstWord,
      overlay: overlay,
      colors: Theme.of(context).colorScheme,
      font: Theme.of(context).textTheme.bodyMedium?.fontFamily,
    ),
    child: AnimatedBuilder(
      animation: played,
      builder: (context, _) => SelectableText.rich(
        key: _key,
        TextSpan(style: Theme.of(context).textTheme.bodyLarge, children: _spans(context)),
        textDirection: directionOf(widget.text),
      ),
    ),
  );

  List<TextSpan> _spans(BuildContext context) {
    if (_at < 0) return [TextSpan(text: widget.text)];
    final colors = Theme.of(context).colorScheme;
    final end = _at + widget.quote.length;
    // The marker is two words wide at its tip. Whole words only, or Arabic letters come apart.
    // The number has already become the first word.
    final start = _from == null || _marked.value == 0 ? 0 : 2;
    final tip = start + _marked.value * (_words.length + 1 - start);
    double covered(int word) => ((tip - word) / 2).clamp(0, 1);
    final done = played.isCompleted
        ? _words.length
        : _words.indexed.takeWhile((w) => covered(w.$1) == 1).length;
    TextStyle marked(double part) => TextStyle(
      backgroundColor: colors.marker.withValues(alpha: part),
      color: Color.lerp(colors.onSurface, colors.onMarker, part),
    );
    return [
      TextSpan(text: widget.text.substring(0, _at)),
      if (done > 0) TextSpan(text: _words.take(done).join(), style: marked(1)),
      for (var i = done; i < _words.length && covered(i) > 0; i++)
        TextSpan(text: _words[i], style: marked(covered(i))),
      TextSpan(text: _words.indexed.skip(done).where((w) => covered(w.$1) == 0).map((w) => w.$2).join()),
      TextSpan(text: widget.text.substring(end)),
    ];
  }
}

/// Paints the number of a source on its way from the answer to the first quoted word.
class NumberPainter extends CustomPainter {
  NumberPainter({
    required this.flight,
    required this.number,
    required this.from,
    required this.to,
    required this.overlay,
    required this.colors,
    this.font,
  }) : super(repaint: flight);

  final Animation<double> flight;
  final int number;

  /// The middle of the number on the screen.
  final Offset from;

  /// The box of the word on the page that it is asked for.
  final Rect? Function(RenderObject? page) to;
  final OverlayState overlay;
  final ColorScheme colors;
  final String? font;

  /// Where the number is now. The sheet and the text still move, so its goal does too.
  Rect? get place {
    final page = overlay.context.findRenderObject();
    if (page is! RenderBox) return null;
    final start = Rect.fromCenter(center: page.globalToLocal(from), width: 26, height: 22);
    return Rect.lerp(start, to(page) ?? start, Curves.easeInOutCubic.transform(flight.value));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final box = place;
    if (box == null) return;
    final t = flight.value;
    // From a tab to a piece of the marker, which has no round corners.
    final shape = RRect.fromRectAndRadius(box, Radius.circular(lerpDouble(8, 0, t)!));
    canvas.drawRRect(shape, Paint()..color = colors.marker);
    final text = TextPainter(
      text: TextSpan(
        text: '$number',
        style: TextStyle(
          color: colors.onMarker.withValues(alpha: 1 - const Interval(.6, 1).transform(t)),
          fontFamily: font,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    text.paint(canvas, box.center - text.size.center(Offset.zero));
    text.dispose();
  }

  @override
  bool shouldRepaint(NumberPainter old) => old.flight != flight || old.colors != colors;
}
