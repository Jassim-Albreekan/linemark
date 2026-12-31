import 'dart:async';
import 'dart:typed_data';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../rag/pages.dart';
import '../theme.dart';

Future<ui.Image> loadPage(String path, int page, int width, {bool Function()? wanted}) async {
  final drawn = await onPdf(_draw(path, page, width), wanted: wanted);
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(drawn.pixels, drawn.width, drawn.height, ui.PixelFormat.bgra8888, done.complete);
  return done.future;
}

// Alone, because a function for another isolate takes everything along that it can see.
({Uint8List pixels, int width, int height}) Function() _draw(String path, int page, int width) =>
    () => drawPage(path, page, width);

/// Loads one page, and frees its memory again.
class PageImage extends StatefulWidget {
  const PageImage({
    super.key,
    required this.path,
    required this.page,
    required this.width,
    required this.builder,
  });

  final String path;
  final int page;

  /// In pixels. Only read once.
  final int width;

  /// Gets null until the page is there.
  final Widget Function(BuildContext context, ui.Image? image) builder;

  @override
  State<PageImage> createState() => _PageImageState();
}

class _PageImageState extends State<PageImage> {
  ui.Image? _image;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final ui.Image image;
    try {
      image = await loadPage(widget.path, widget.page, widget.width, wanted: () => mounted);
    } on Exception {
      return; // the file was deleted meanwhile, or this page is gone from the screen
    }
    mounted ? setState(() => _image = image) : image.dispose();
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _image);
}

/// Where the whole page lies so that the marked line is in the middle of a [view], and large enough to read.
Rect pageAround(List<Rect> boxes, Size page, Size view) {
  final aspect = page.height / page.width;
  if (boxes.isEmpty) return Rect.fromLTWH(0, 0, view.width, view.width * aspect);
  final all = boxes.reduce((a, b) => a.expandToInclude(b));
  final row = ([for (final b in boxes) b.height]..sort())[boxes.length ~/ 2];
  // A row 26 high is about the size of the text in the chat. But never cut off the line at its sides.
  final zoom = (26 / (row * aspect * view.width)).clamp(1.0, max(1.0, .93 / all.width));
  final width = view.width * zoom, height = width * aspect;
  final top = all.height * height > .8 * view.height
      ? 28 - all.top * height
      : view.height / 2 - all.center.dy * height;
  return Rect.fromLTWH(
    (view.width / 2 - all.center.dx * width).clamp(view.width - width, 0),
    height <= view.height ? 0 : top.clamp(view.height - height, 0),
    width,
    height,
  );
}

/// Paints a page as print on the paper of the app, and the marker over the [boxes], row after row.
class PagePainter extends CustomPainter {
  PagePainter({required this.image, required this.boxes, required this.marked, required this.fromRight})
    : super(repaint: marked);

  final ui.Image image;

  /// Parts of the page, from 0 to 1.
  final List<Rect> boxes;

  /// How much of the line is marked, from 0 to 1.
  final Animation<double> marked;

  /// Whether the marker runs from right to left.
  final bool fromRight;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Offset.zero & size,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = ColorFilter.mode(pagePaper, BlendMode.multiply),
    );
    var left = marked.value * boxes.fold(0.0, (sum, b) => sum + b.width);
    // The print stays black below it, as with a real marker.
    final pen = Paint()
      ..color = pageMarker
      ..blendMode = BlendMode.multiply;
    for (final part in boxes) {
      if (left <= 0) return;
      final done = min(1.0, left / part.width);
      left -= part.width;
      final row = Rect.fromLTRB(
        part.left * size.width,
        part.top * size.height,
        part.right * size.width,
        part.bottom * size.height,
      );
      final edge = row.height * .16, slant = row.height * .28;
      final way = (row.width + 2 * edge) * done;
      double x(double at) => fromRight ? row.right + edge - at : row.left - edge + at;
      canvas.drawPath(
        Path()..addPolygon([
          Offset(x(0), row.top),
          Offset(x(way + slant / 2), row.top),
          Offset(x(max(0, way - slant / 2)), row.bottom),
          Offset(x(0), row.bottom),
        ], true),
        pen,
      );
    }
  }

  @override
  bool shouldRepaint(PagePainter old) =>
      old.image != image || old.boxes != boxes || old.marked != marked || old.fromRight != fromRight;
}
