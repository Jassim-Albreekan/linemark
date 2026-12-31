import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../Providers/message_model.dart';
import '../Providers/source_page.dart';
import '../Providers/text_direction.dart';
import '../Widgets/marked_page.dart';
import '../theme.dart';
import '../words.dart';

/// All pages of the file behind a source. The page of the sheet grows into this screen, so it stays the same page.
class PagesScreen extends StatefulWidget {
  const PagesScreen({
    super.key,
    required this.source,
    required this.citation,
    required this.first,
    required this.window,
    required this.lies,
  });

  final SourcePage source;
  final Citation citation;

  /// The page as the sheet shows it. It belongs to this screen from now on.
  final ui.Image first;

  /// The part of the screen where the sheet shows the page, and where the whole page [lies] behind it.
  final Rect window, lies;

  static Route<void> route({
    required SourcePage source,
    required Citation citation,
    required ui.Image first,
    required Rect window,
    required Rect lies,
    required Duration time,
  }) => PageRouteBuilder(
    opaque: false,
    transitionDuration: time,
    reverseTransitionDuration: time,
    pageBuilder: (_, _, _) =>
        PagesScreen(source: source, citation: citation, first: first, window: window, lies: lies),
  );

  @override
  State<PagesScreen> createState() => _PagesScreenState();
}

class _PagesScreenState extends State<PagesScreen> {
  late final int _start = widget.source.page - 1;
  late int _now = _start;
  late final _pages = PageController(initialPage: _start);
  final _strip = ScrollController();
  final _zoom = TransformationController();
  int _fingers = 0;

  bool get _zoomed => _zoom.value.getMaxScaleOnAxis() > 1.01;

  @override
  void dispose() {
    _pages.dispose();
    _strip.dispose();
    _zoom.dispose();
    widget.first.dispose();
    super.dispose();
  }

  void _goTo(int page) {
    _zoom.value = Matrix4.identity();
    if (page == _now) return;
    final time = motion(context, 320);
    // A long way would run through all pages in between.
    if (time == Duration.zero || (page - _now).abs() > 3) {
      _pages.jumpToPage(page);
    } else {
      _pages.animateToPage(page, duration: time, curve: Curves.easeOutCubic);
    }
  }

  void _turned(int page) {
    _zoom.value = Matrix4.identity();
    setState(() => _now = page);
    if (!_strip.hasClients) return;
    final to = (PageThumb.width * (page + .5) - _strip.position.viewportDimension / 2).clamp(
      0.0,
      _strip.position.maxScrollExtent,
    );
    final time = motion(context);
    time == Duration.zero ? _strip.jumpTo(to) : _strip.animateTo(to, duration: time, curve: Curves.easeOut);
  }

  /// Where a page lies on a screen of this [size].
  static Rect _fit(Size page, Size size) {
    final scale = min(size.width / page.width, size.height / page.height);
    return Alignment.center.inscribe(page * scale, Offset.zero & size);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = widget.citation, sizes = widget.source.sizes;
    final opening = ModalRoute.of(context)!.animation!;
    final top = MediaQuery.paddingOf(context).top + kToolbarHeight;
    return AnimatedBuilder(
      animation: opening,
      builder: (context, _) {
        final fade = opening.drive(CurveTween(curve: Curves.easeOut));
        return Material(
          color: theme.scaffoldBackgroundColor.withValues(alpha: fade.value),
          child: Column(
            children: [
              FadeTransition(
                opacity: fade,
                child: AppBar(
                  title: Column(
                    children: [
                      Text(
                        c.documentName,
                        textDirection: directionOf(c.documentName),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                      Text(context.words.pageOf(_now + 1, sizes.length), style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) {
                    // Back on another page there is nothing to shrink into.
                    final grows = opening.value < 1 && _now == _start && !_zoomed;
                    if (grows) return _growing(box.biggest, opening.value, top);
                    return Opacity(opacity: opening.value, child: _viewer(box.biggest));
                  },
                ),
              ),
              if (sizes.length > 1)
                FadeTransition(
                  opacity: fade,
                  child: SafeArea(
                    top: false,
                    child: SizedBox(
                      height: 92,
                      child: ListView.builder(
                        controller: _strip,
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        itemExtent: PageThumb.width,
                        itemCount: sizes.length,
                        itemBuilder: (_, i) => PageThumb(
                          key: ValueKey(i),
                          path: widget.source.path!,
                          page: i + 1,
                          size: sizes[i],
                          current: i == _now,
                          onTap: () => _goTo(i),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _marked(ui.Image image, {required bool line}) => RepaintBoundary(
    child: CustomPaint(
      painter: PagePainter(
        image: image,
        boxes: line ? widget.source.boxes ?? const [] : const [],
        marked: const AlwaysStoppedAnimation(1),
        fromRight: directionOf(widget.citation.quote) == TextDirection.rtl,
      ),
    ),
  );

  Widget _growing(Size size, double value, double top) {
    final t = Curves.easeInOutCubic.transform(value);
    final fit = _fit(widget.source.sizes[_start], size);
    final place = Rect.lerp(widget.lies.translate(0, -top), fit, t)!;
    final window = Rect.lerp(widget.window.translate(0, -top), Offset.zero & size, t)!;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fromRect(
          rect: window,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12 * (1 - t)),
            child: Stack(
              children: [
                Positioned.fromRect(
                  rect: place.shift(-window.topLeft),
                  child: _marked(widget.first, line: true),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _viewer(Size size) {
    final sizes = widget.source.sizes, boxes = widget.source.boxes ?? const [];
    final sharp = (size.width * MediaQuery.devicePixelRatioOf(context) * 1.6).clamp(1, 2200).round();
    return Stack(
      children: [
        Listener(
          // With two fingers the page is zoomed and must not be turned.
          onPointerDown: (_) => setState(() => _fingers++),
          onPointerUp: (_) => setState(() => _fingers--),
          onPointerCancel: (_) => setState(() => _fingers--),
          child: ListenableBuilder(
            listenable: _zoom,
            builder: (context, _) => PageView.builder(
              controller: _pages,
              physics: _zoomed || _fingers > 1 ? const NeverScrollableScrollPhysics() : null,
              onPageChanged: _turned,
              itemCount: sizes.length,
              itemBuilder: (context, i) => InteractiveViewer(
                transformationController: i == _now ? _zoom : null,
                maxScale: 6,
                panEnabled: _zoomed,
                child: Center(
                  child: SizedBox.fromSize(
                    size: _fit(sizes[i], size).size,
                    child: Semantics(
                      image: true,
                      label: i == _start
                          ? '${context.words.page(i + 1)}: ${widget.citation.quote}'
                          : context.words.page(i + 1),
                      child: PageImage(
                        path: widget.source.path!,
                        page: i + 1,
                        width: sharp,
                        builder: (_, image) => image == null
                            ? i == _start
                                  ? _marked(widget.first, line: true)
                                  : ColoredBox(color: pagePaper)
                            : _marked(image, line: i == _start),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (boxes.isNotEmpty)
          ListenableBuilder(
            listenable: _zoom,
            builder: (context, _) {
              final fit = _fit(sizes[_start], size);
              final line = Offset(0, fit.top + boxes.first.center.dy * fit.height);
              final y = _now == _start ? MatrixUtils.transformPoint(_zoom.value, line).dy : line.dy;
              return PositionedDirectional(
                end: 0,
                top: (y - 24).clamp(0, max(0, size.height - 48)),
                child: _LineTab(number: widget.citation.number, onTap: () => _goTo(_start)),
              );
            },
          ),
      ],
    );
  }
}

/// A tab at the edge of the file, at the height of the quoted line.
class _LineTab extends StatelessWidget {
  const _LineTab({required this.number, required this.onTap});

  final int number;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const round = Radius.circular(8);
    return Tooltip(
      message: context.words.backToLine,
      child: Semantics(
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Container(
                width: 30,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.marker,
                  borderRadius: const BorderRadiusDirectional.only(topStart: round, bottomStart: round),
                ),
                child: Text(
                  '$number',
                  textScaler: TextScaler.noScaling,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(color: colors.onMarker, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A small page at the bottom. The one that is open has a yellow frame.
class PageThumb extends StatelessWidget {
  const PageThumb({
    super.key,
    required this.path,
    required this.page,
    required this.size,
    required this.current,
    required this.onTap,
  });

  static const width = 56.0;

  final String path;
  final int page;
  final Size size;
  final bool current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: current,
    label: context.words.page(page),
    excludeSemantics: true,
    onTap: onTap,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Center(
          child: AspectRatio(
            aspectRatio: size.width / size.height,
            child: AnimatedContainer(
              duration: motion(context),
              foregroundDecoration: BoxDecoration(
                border: Border.all(
                  color: current ? Theme.of(context).colorScheme.marker : Colors.transparent,
                  width: 3,
                ),
              ),
              child: PageImage(
                path: path,
                page: page,
                width: (width * MediaQuery.devicePixelRatioOf(context)).round(),
                builder: (_, image) => image == null
                    ? ColoredBox(color: pagePaper)
                    : RawImage(
                        image: image,
                        fit: BoxFit.fill,
                        color: pagePaper,
                        colorBlendMode: BlendMode.multiply,
                      ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
