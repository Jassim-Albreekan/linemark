import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../Providers/api_exception.dart';
import '../Providers/documents.dart';
import '../Providers/paper_reader.dart';
import '../Widgets/common.dart';
import '../Widgets/glyphs.dart';
import '../Widgets/line_icon.dart';
import '../Widgets/marked_page.dart';
import '../Widgets/movement.dart';
import '../Widgets/reading_page.dart';
import '../rag/clean.dart';
import '../rag/pages.dart';
import '../theme.dart';
import '../words.dart';
import 'documents_screen.dart' show PickedFile;

/// Takes photos of paper and adds them as a document. Returns its ID, or null if the user stops.
Future<String?> addScan(
  BuildContext context,
  DocumentsController documents, {
  required ScanPaper scan,
  required PaperReader reader,
}) async {
  // Before somebody takes twenty photos for nothing.
  documents
    ..checkAi()
    ..checkRoom();
  final pdf = await scan();
  if (pdf == null || !context.mounted) return null;
  return Navigator.of(context).push(
    MaterialPageRoute<String>(
      builder: (_) => ScanScreen(
        pdf: pdf,
        reader: reader,
        onAdd: (name, read) => documents.upload(name, pdf, read: read, paper: true),
      ),
    ),
  );
}

/// Adds a file. If some of its pages are only pictures, the user can let the app read them.
Future<String?> addFile(
  BuildContext context,
  DocumentsController documents,
  PickedFile file, {
  required PaperReader reader,
}) async {
  try {
    return await documents.upload(file.name, file.bytes);
  } on PicturePages catch (pictures) {
    if (!context.mounted) return null;
    final yes = await ask(
      context,
      text: context.words.onlyPictures,
      no: context.words.cancel,
      yes: context.words.readThem,
    );
    if (!yes || !context.mounted) return null;
    return Navigator.of(context).push(
      MaterialPageRoute<String>(
        builder: (_) => ScanScreen(
          name: file.name,
          pdf: file.bytes,
          pages: pictures.pages,
          reader: reader,
          onAdd: (name, read) => documents.upload(name, file.bytes, read: read),
        ),
      ),
    );
  }
}

/// Reads pages that are pictures, and lets the user check the text. Nothing is saved before [onAdd].
class ScanScreen extends StatefulWidget {
  const ScanScreen({
    super.key,
    this.name,
    required this.pdf,
    this.pages,
    required this.reader,
    required this.onAdd,
  });

  /// The name of the file. A scan with the camera has none yet, so the user gives it one here.
  final String? name;
  final Uint8List pdf;

  /// The pages to read. Null means all.
  final List<int>? pages;
  final PaperReader reader;

  /// Saves the document and returns its ID.
  final Future<String> Function(String name, Map<int, ReadPage> read) onAdd;

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> with SingleTickerProviderStateMixin {
  late final Future<Directory> _folder = Directory.systemTemp.createTemp('linemark_scan');
  late String _path;
  List<int> _pages = [];
  final _read = <int, ReadPage>{};

  /// The page on the screen, and its picture.
  int _page = 1;
  ui.Image? _image;
  double _progress = 0;
  bool _checking = false, _failed = false, _adding = false, _changed = false;

  ReadWord? _word, _done;
  final _now = GlobalKey();
  late final _fading = AnimationController(vsync: this, value: 1);
  TextEditingController? _name;

  bool get _isScan => widget.name == null;
  int get _open => _read.values.fold(0, (sum, page) => sum + page.openCount);
  bool get _nothing => _read.values.every((page) => page.words.isEmpty);

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  @override
  void dispose() {
    if (!_checking) widget.reader.stop().ignore();
    // A photo must not stay behind in a folder that nobody looks at.
    _folder.then((folder) => folder.delete(recursive: true)).ignore();
    _image?.dispose();
    _name?.dispose();
    _fading.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    try {
      if (_pages.isEmpty) {
        _path = '${(await _folder).path}/scan.pdf';
        await File(_path).writeAsBytes(widget.pdf);
        final count = (await _sizes(_path)).length;
        _pages = widget.pages ?? [for (var i = 1; i <= count; i++) i];
      }
      for (final page in _pages) {
        if (!mounted) return;
        if (_read.containsKey(page)) continue; // from before the problem
        setState(() => _progress = 0);
        await _show(page);
        final photo = await _prepare(_path, page);
        if (!mounted) return;
        final read = await widget.reader.read(photo.gray, photo.width, photo.height, (progress) {
          if (mounted) setState(() => _progress = progress);
        });
        if (!mounted) return;
        setState(() {
          _progress = 1;
          _read[page] = read;
        });
        // Long enough to see what was read.
        await Future<void>.delayed(motion(context, 500));
      }
      // A page of a table can have numbers only. They are as uncertain as on the pages before it.
      if (_read.values.any((page) => page.hasArabic)) {
        for (final page in _read.values) {
          page.openNumbers();
        }
      }
      await _show(_pages.first);
      if (!mounted) return;
      if (_isScan) _name = TextEditingController(text: _firstLine ?? _today);
      setState(() => _checking = true);
      _fading.duration = motion(context, 400);
    } catch (_) {
      // Also an Error, for example a picture that is too large for the memory.
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _show(int page) async {
    final image = await loadPage(_path, page, _width);
    if (!mounted) return image.dispose();
    final old = _image;
    setState(() {
      _image = image;
      _page = page;
    });
    // It is still on the screen until the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
  }

  /// A good name for a scan: its first real line.
  String? get _firstLine {
    for (final row in _read[_pages.first]!.printed) {
      if (RegExp(r'\p{L}{3}', unicode: true).hasMatch(row.text)) {
        final words = row.text.split(' ');
        while (words.length > 1 && words.join(' ').length > 60) {
          words.removeLast();
        }
        final name = words.join(' ');
        return name.substring(0, min(60, name.length));
      }
    }
    return null;
  }

  String get _today => context.words.scanOf(DateTime.now().toIso8601String().substring(0, 10));

  // ---- Checking ----------------------------------------------------------------------------------

  Future<void> _choose(int page, ReadWord? word) async {
    if (page != _page) {
      try {
        await _show(page);
      } on Exception {
        return; // cannot happen: this page was just read
      }
      if (!mounted) return;
    }
    setState(() => _word = word);
    if (word == null) return FocusScope.of(context).unfocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _now.currentContext;
      if (row == null) return;
      Scrollable.ensureVisible(
        row,
        alignment: .4,
        duration: motion(context, 320),
        curve: Curves.easeInOutCubic,
      );
    });
  }

  /// Goes to the next open place after the one that is checked now, or around to the first one.
  Future<void> _next() {
    final all = [
      for (final page in _pages)
        for (final word in _read[page]!.words) (page, word),
    ];
    final at = all.indexWhere((w) => w.$2 == (_word ?? _done)) + 1;
    final open = [...all.skip(at), ...all.take(at)].where((w) => w.$2.open).firstOrNull;
    return _choose(open?.$1 ?? _page, open?.$2);
  }

  void _checked(String text) {
    final word = _word!;
    HapticFeedback.selectionClick();
    setState(() {
      _changed = true;
      _read[_page]!.correct(word, text);
      _done = word;
    });
    _fading.forward(from: 0);
    unawaited(_next());
  }

  Future<void> _add() async {
    final words = context.words, open = _open;
    if (open > 0) {
      final yes = await ask(
        context,
        title: words.addUnchecked,
        text: words.addUncheckedText(open),
        no: words.keepChecking,
        yes: words.addAnyway,
      );
      if (!yes || !mounted) return;
    }
    setState(() => _adding = true);
    final typed = _name?.text.trim() ?? widget.name!;
    await tryOrTell(context, () async {
      final id = await widget.onAdd(typed.isEmpty ? _today : typed, _read);
      if (mounted) Navigator.pop(context, id);
    });
    if (mounted) setState(() => _adding = false);
  }

  Future<void> _back() async {
    if (_word != null) return _choose(_page, null);
    final words = context.words;
    final yes = await ask(
      context,
      title: words.stopWithoutSaving,
      text: words.stopWithoutSavingText,
      no: words.cancel,
      yes: words.stop,
    );
    if (yes && mounted) Navigator.pop(context);
  }

  // ---- The screen --------------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final words = context.words, theme = Theme.of(context);
    final nothing = _checking && _nothing;
    return PopScope(
      canPop: _word == null && !_adding && (nothing || !_isScan && !_changed),
      onPopInvokedWithResult: (left, _) {
        if (!left && !_adding) unawaited(_back());
      },
      child: Scaffold(
        appBar: AppBar(
          title: !_checking || nothing
              ? null
              : Column(
                  children: [
                    Text(words.checkText),
                    Semantics(
                      liveRegion: true,
                      child: Swap(
                        child: Text(
                          _open == 0 ? words.allChecked : words.placesToCheck(_open),
                          key: ValueKey(_open),
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ),
                  ],
                ),
        ),
        body: SafeArea(
          child: _failed
              ? Failure(
                  text: words.notReadable,
                  onRetry: () {
                    setState(() => _failed = false);
                    unawaited(_start());
                  },
                )
              : nothing
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      words.noTextFound,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge,
                    ),
                  ),
                )
              : LayoutBuilder(builder: (context, box) => _layout(context, box.biggest)),
        ),
      ),
    );
  }

  Widget _layout(BuildContext context, Size size) {
    final image = _image;
    final photo = image == null
        ? const Center(child: CircularProgressIndicator())
        : PaperPhoto(
            image: image,
            page: _page,
            word: _word,
            read: _read[_page],
            progress: _checking ? null : _progress,
            onTap: _checking && !_adding ? (word) => _choose(_page, word) : null,
          );
    if (size.width >= wideFrom && _checking) {
      return Row(
        children: [
          Expanded(child: photo),
          Expanded(child: _text()),
        ],
      );
    }
    // With the keyboard on a small phone, the word and its field matter most.
    final room = max(0.0, _checking ? min(size.height * .42, size.height - 220) : size.height - 88);
    return Column(
      children: [
        ConstrainedBox(
          // The keyboard can take the room faster than the photo gets smaller.
          constraints: BoxConstraints(maxHeight: size.height),
          child: AnimatedContainer(
            duration: motion(context, 420),
            curve: Curves.easeInOutCubic,
            height: room,
            padding: EdgeInsets.symmetric(horizontal: _checking ? 0 : 24),
            child: photo,
          ),
        ),
        Expanded(child: _checking ? Appear(child: _text()) : _reading()),
      ],
    );
  }

  Widget _reading() => Center(
    child: SingleChildScrollView(
      child: Semantics(
        liveRegion: true,
        child: Text(
          _pages.isEmpty ? '' : context.words.readingPage(_pages.indexOf(_page) + 1, _pages.length),
          style: Theme.of(context).textTheme.bodyLarge,
        ),
      ),
    ),
  );

  /// The text with its buttons. The field for a word may take most of the room when there is little.
  Widget _text() => LayoutBuilder(builder: (context, box) => _textIn(box.maxHeight));

  Widget _textIn(double height) {
    final words = context.words, theme = Theme.of(context), read = _read[_page]!;
    final word = _word;
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            key: ValueKey(_page),
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: ReadingWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_pages.length > 1) _turning(),
                  if (_name != null && _page == _pages.first)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
                      child: TextField(
                        controller: _name,
                        maxLength: 60,
                        textInputAction: TextInputAction.done,
                        decoration: InputDecoration(labelText: words.nameOfScan, counterText: ''),
                      ),
                    ),
                  if (read.looksLikeTable)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const LineIcon(Glyph.eye, active: true),
                          const SizedBox(width: 12),
                          Expanded(child: Text(words.arabicTable, style: theme.textTheme.bodyMedium)),
                        ],
                      ),
                    ),
                  ReadText(
                    read: read,
                    word: word,
                    onTap: (word) => _adding ? null : _choose(_page, word),
                    now: _now,
                    done: _done,
                    fading: _fading,
                  ),
                ],
              ),
            ),
          ),
        ),
        Container(
          constraints: BoxConstraints(maxHeight: height * .7),
          foregroundDecoration: BoxDecoration(
            border: Border(top: BorderSide(color: theme.colorScheme.outlineVariant)),
          ),
          child: SingleChildScrollView(
            child: ReadingWidth(
              child: Resize(
                child: word != null
                    ? WordBar(
                        key: ObjectKey(word),
                        word: word,
                        onDone: _checked,
                        onLater: () => _choose(_page, null),
                      )
                    : _buttons(),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buttons() {
    final add = Text(context.words.addToDocuments);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: _open == 0 || _adding
          ? SizedBox(
              width: double.infinity,
              child: Pressing(
                enabled: !_adding,
                child: FilledButton(
                  onPressed: _adding ? null : _add,
                  child: _adding
                      ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : add,
                ),
              ),
            )
          : OverflowBar(
              alignment: MainAxisAlignment.end,
              overflowAlignment: OverflowBarAlignment.end,
              spacing: 8,
              children: [
                Pressing(
                  child: TextButton(onPressed: _add, child: add),
                ),
                Pressing(
                  child: FilledButton(onPressed: _next, child: Text(context.words.startChecking)),
                ),
              ],
            ),
    );
  }

  Widget _turning() {
    final at = _pages.indexOf(_page);
    Widget button(int to, String tooltip, {bool ahead = false}) => Pressing(
      enabled: to >= 0 && to < _pages.length,
      child: IconButton(
        tooltip: tooltip,
        onPressed: to < 0 || to >= _pages.length || _adding ? null : () => _choose(_pages[to], null),
        icon: Transform.flip(flipX: ahead, child: const LineIcon(Glyph.back)),
      ),
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        button(at - 1, context.words.previousPage),
        Flexible(
          child: Text(
            context.words.pageOf(at + 1, _pages.length),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
        button(at + 1, context.words.nextPage, ahead: true),
      ],
    );
  }
}

const _width = 1400; // of the picture on the screen. Sharp enough for one word

// Alone, because a function for another isolate takes everything along that it can see.
Future<List<Size>> _sizes(String path) => onPdf(() => pageSizes(path));

/// The page as the reader wants it: like A4 with 200 dots for each inch, without shadows.
Future<({Uint8List gray, int width, int height})> _prepare(String path, int page) => onPdf(() {
  final size = pageSizes(path)[page - 1];
  final width = 2339 * size.width ~/ max(size.width, size.height);
  final photo = drawPage(path, page, max(width, 600));
  return (gray: clean(photo.pixels, photo.width, photo.height), width: photo.width, height: photo.height);
});
