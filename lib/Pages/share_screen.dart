import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';

import '../Providers/message_model.dart';
import '../Providers/source_page.dart';
import '../Widgets/clipping.dart';
import '../Widgets/common.dart';
import '../Widgets/line_icon.dart';
import '../Widgets/marked_page.dart';
import '../Widgets/movement.dart';
import '../rag/picture_pdf.dart';
import '../app_name.dart';
import '../theme.dart';
import '../words.dart';

/// Tears an answer out of the chat and shows exactly what will be sent.
class ShareScreen extends StatefulWidget {
  const ShareScreen({
    super.key,
    required this.question,
    required this.answer,
    required this.loadPage,
    this.from,
    this.send = _share,
  });

  final String question;
  final Message answer;
  final Future<SourcePage> Function(Citation) loadPage;

  /// Where the answer stands in the chat. Only read once.
  final Rect? from;
  final Future<void> Function(ShareParams) send;

  static Future<void> _share(ShareParams what) => SharePlus.instance.share(what);

  /// The chat stays visible for a moment, while the answer lifts from it.
  static Route<void> route(ShareScreen screen, Duration time) => PageRouteBuilder(
    transitionDuration: time,
    reverseTransitionDuration: time,
    pageBuilder: (_, _, _) => screen,
    transitionsBuilder: (_, shown, _, child) => FadeTransition(
      opacity: CurvedAnimation(parent: shown, curve: const Interval(0, .6)),
      child: child,
    ),
  );

  @override
  State<ShareScreen> createState() => _ShareScreenState();
}

class _ShareScreenState extends State<ShareScreen> with SingleTickerProviderStateMixin, PlayOnce {
  @override
  bool get animate => widget.from != null;
  @override
  int get length => 450;
  @override
  Curve get curve => Curves.linear;

  late final _lift = CurveTween(curve: const Interval(0, .7, curve: Curves.easeOutCubic)).animate(played);
  late final _tear = CurveTween(curve: const Interval(.3, 1, curve: Curves.easeInOut)).animate(played);

  final _paper = GlobalKey();
  List<ClippingSource>? _sources;
  bool _fits = true, _busy = false;

  /// In real pixels for each one of the clipping. Sharp on every phone.
  static const _sharp = 3.0;

  /// The ground around the clipping in a picture.
  static const _ground = 20.0;

  /// Many phones cannot draw a picture that is higher than 8192 pixels.
  static const _highest = 8192 / _sharp - 2 * _ground;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    for (final source in _sources ?? const <ClippingSource>[]) {
      source.image?.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final sources = <ClippingSource>[];
    for (final (i, c) in widget.answer.citations.indexed) {
      var page = const SourcePage();
      ui.Image? image;
      try {
        if (c.url == null) page = await widget.loadPage(c);
        if (i < Clipping.shownSources && page.path != null && page.boxes != null) {
          final width = (cutOut(page).lies.width * _sharp).clamp(1, 3000).round();
          image = await loadPage(page.path!, page.page, width);
        }
      } catch (_) {
        // A damaged file, or too little memory. The sentence is there.
      }
      sources.add(ClippingSource(c, page, image));
    }
    if (!mounted) {
      for (final source in sources) {
        source.image?.dispose();
      }
      return;
    }
    setState(() => _sources = sources);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _fits = _sheet.size.height <= _highest);
    });
  }

  _RenderSheet get _sheet => _paper.currentContext!.findRenderObject()! as _RenderSheet;

  // ---- What is sent ------------------------------------------------------------------------------

  Future<void> _send(Future<void> Function() how) async {
    setState(() => _busy = true);
    await tryOrTell(context, how);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _sendText() => widget.send(
    ShareParams(
      text: clippingText(question: widget.question, answer: widget.answer.message, sources: _sources!),
    ),
  );

  Future<void> _sendFile(String ending, String type, Future<Uint8List> Function() make) async {
    final bytes = await make();
    final folder = await Directory.systemTemp.createTemp('linemark_share');
    try {
      final file = File('${folder.path}/$appName.$ending');
      await file.writeAsBytes(bytes);
      await widget.send(ShareParams(files: [XFile(file.path, mimeType: type)]));
    } finally {
      await folder.delete(recursive: true); // the share window has its own copy, see [clearTemporary]
    }
  }

  /// The clipping lies on the green of the logo.
  Future<Uint8List> _picture() async {
    final sheet = _sheet, size = sheet.size;
    final paper = await sheet.part(Offset.zero & size, _sharp);
    final recorder = ui.PictureRecorder();
    final at = const Offset(_ground, _ground) & size;
    final shape = TornEdge(
      const AlwaysStoppedAnimation(1),
      fromRight: wordsOf(widget.answer.message) == arabic,
    ).getClip(size);
    Canvas(recorder)
      ..scale(_sharp)
      ..drawColor(Logo.pine, BlendMode.src)
      ..drawShadow(shape.shift(at.topLeft), paperShadow, 5, false)
      ..drawImageRect(
        paper,
        Rect.fromLTWH(0, 0, paper.width.toDouble(), paper.height.toDouble()),
        at,
        Paint()..filterQuality = FilterQuality.medium,
      );
    final drawing = recorder.endRecording();
    final picture = await drawing.toImage(
      ((size.width + 2 * _ground) * _sharp).round(),
      ((size.height + 2 * _ground) * _sharp).round(),
    );
    try {
      return (await picture.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    } finally {
      paper.dispose();
      drawing.dispose();
      picture.dispose();
    }
  }

  /// Page after page, and only the pressed ones are kept: each has 12 MB of pixels, and the AI needs the memory too.
  Future<Uint8List> _pdf() async {
    const sharp = 4.0;
    final sheet = _sheet, pages = <Pressed>[];
    final end = sheet.size.height - tornEdge;
    var top = 0.0;
    while (top < end) {
      final high = min(end - top, sheet.size.width * pageRatio);
      final image = await sheet.part(Rect.fromLTWH(0, top, sheet.size.width, high), sharp);
      final ui.Image(:width, :height) = image;
      final rgba = (await image.toByteData())!.buffer.asUint8List();
      image.dispose();
      final last = top + high >= end;
      final cut = last ? height : quietRow(rgba, width, height - 1, height ~/ 2);
      pages.add(await _press(Uint8List.sublistView(rgba, 0, cut * width * 4), width, cut));
      top = last ? end : top + cut / sharp;
    }
    return compute(picturePdf, pages);
  }

  // ---- The screen --------------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final words = context.words;
    return Scaffold(
      appBar: AppBar(title: Text(words.share)),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Center(child: _moving(_clipping())),
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: box.maxHeight * .6),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: _buttons(words),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// From its place in the chat to the middle, a little turned on the way.
  Widget _moving(Widget clipping) {
    final target = MediaQuery.paddingOf(context).top + kToolbarHeight + 16;
    final way = (widget.from?.top ?? target) - target;
    return AnimatedBuilder(
      animation: played,
      builder: (_, child) => Transform.translate(
        offset: Offset(0, way * (1 - _lift.value)),
        child: Transform.rotate(
          angle: (context.rightToLeft ? 1 : -1) * 1.2 * pi / 180 * sin(pi * played.value),
          child: child,
        ),
      ),
      child: clipping,
    );
  }

  Widget _clipping() => FittedBox(
    fit: BoxFit.scaleDown,
    child: DecoratedBox(
      decoration: const BoxDecoration(
        boxShadow: [BoxShadow(color: paperShadow, blurRadius: 18, offset: Offset(0, 6))],
      ),
      child: _Sheet(
        key: _paper,
        child: Clipping(
          question: widget.question,
          answer: widget.answer.message,
          sources: _sources ?? const [],
          torn: _tear,
        ),
      ),
    ),
  );

  Widget _buttons(L10n words) {
    final ready = _sources != null && !_busy;
    final kinds = [
      Pressing(
        enabled: ready && _fits,
        child: FilledButton(
          onPressed: ready && _fits ? () => _send(() => _sendFile('png', 'image/png', _picture)) : null,
          child: Text(words.picture),
        ),
      ),
      Pressing(
        enabled: ready,
        child: OutlinedButton(
          onPressed: ready ? () => _send(() => _sendFile('pdf', 'application/pdf', _pdf)) : null,
          child: const Text('PDF'),
        ),
      ),
      Pressing(
        enabled: ready,
        child: OutlinedButton(onPressed: ready ? () => _send(_sendText) : null, child: Text(words.textView)),
      ),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!_fits)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(words.tooLongForPicture, textAlign: TextAlign.center),
          ),
        Wrap(alignment: WrapAlignment.center, spacing: 12, runSpacing: 8, children: kinds),
      ],
    );
  }
}

/// Like [RepaintBoundary], but it can also give a part of its picture. A long clipping is too much for one.
class _Sheet extends SingleChildRenderObjectWidget {
  const _Sheet({super.key, super.child});

  @override
  _RenderSheet createRenderObject(BuildContext context) => _RenderSheet();
}

class _RenderSheet extends RenderRepaintBoundary {
  Future<ui.Image> part(Rect part, double sharp) => (layer! as OffsetLayer).toImage(part, pixelRatio: sharp);
}

// Alone, because a function for another isolate takes everything along that it can see.
Future<Pressed> _press(Uint8List rgba, int width, int height) =>
    Isolate.run(() => pressed(rgba, width, height));
