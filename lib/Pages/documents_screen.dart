import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../Providers/api_exception.dart';
import '../Providers/documents.dart';
import '../Providers/paper_reader.dart';
import '../Providers/text_direction.dart';
import '../theme.dart';
import '../Widgets/animated_rows.dart';
import '../Widgets/common.dart';
import '../Widgets/delete_button.dart';
import '../Widgets/download_card.dart';
import '../Widgets/movement.dart';
import '../Widgets/glyphs.dart';
import '../Widgets/line_icon.dart';
import '../words.dart';
import 'scan_screen.dart';

/// A file that the user chose, already in memory.
typedef PickedFile = ({String name, Uint8List bytes});

/// Opens the phone's file picker. Returns null if the user cancels.
Future<PickedFile?> pickDocument() async {
  try {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: DocumentsController.extensions,
    );
    if (file == null) return null;
    // Check the size first, so a huge file is never read into memory.
    if ((await file.length() ?? 0) > DocumentsController.maxBytes) {
      throw const ApiException('file_too_large', 'This file is larger than 20 MB.');
    }
    return (name: file.name, bytes: await file.readAsBytes());
  } finally {
    // Android gives us a copy in the cache folder, and nobody else deletes it.
    await FilePicker.clearTemporaryFiles().catchError((Object _) {});
  }
}

/// The list of documents. Here the user adds, scans, opens and deletes them.
class DocumentsScreen extends StatefulWidget {
  const DocumentsScreen({
    super.key,
    required this.controller,
    this.pick = pickDocument,
    this.scan,
    this.reader = const PhonePaperReader(),
  });

  final DocumentsController controller;
  final Future<PickedFile?> Function() pick;

  /// Null where the phone has no scanner.
  final ScanPaper? scan;
  final PaperReader reader;

  @override
  State<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends State<DocumentsScreen> {
  final _scroll = ScrollController();
  @override
  void initState() {
    super.initState();
    // After the first frame, because it may notify listeners that are being built.
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.controller.refresh());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _upload() => _add(() async {
    final file = await widget.pick();
    if (file == null || !mounted) return null;
    return addFile(context, widget.controller, file, reader: widget.reader);
  });

  Future<void> _scan() =>
      _add(() => addScan(context, widget.controller, scan: widget.scan!, reader: widget.reader));

  Future<void> _add(Future<String?> Function() how) => tryOrTell(context, () async {
    if (await how() == null || !mounted || !_scroll.hasClients) return;
    // The new file is at the top.
    final time = motion(context, 320);
    time == Duration.zero
        ? _scroll.jumpTo(0)
        : unawaited(_scroll.animateTo(0, duration: time, curve: Curves.easeOutCubic));
  });

  Future<void> _delete(Document d) async {
    final yes = await askDelete(
      context,
      title: context.words.deleteDocument,
      text: context.words.deleteDocumentText(d.fileName),
    );
    if (yes && mounted) await tryOrTell(context, () => widget.controller.delete(d.id));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          leading: Navigator.canPop(context) ? const Pressing(child: BackButton()) : null,
          title: Text(context.words.documents),
        ),
        floatingActionButton: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          spacing: 12,
          children: [
            if (widget.scan != null)
              Pressing(
                enabled: !widget.controller.uploading,
                child: FloatingActionButton.extended(
                  heroTag: 'scan',
                  backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                  foregroundColor: Theme.of(context).colorScheme.onPrimaryContainer,
                  onPressed: widget.controller.uploading ? null : _scan,
                  icon: LineIcon(Glyph.scan, color: Theme.of(context).colorScheme.primary),
                  label: Text(context.words.scanPaper),
                ),
              ),
            Pressing(
              enabled: !widget.controller.uploading,
              child: FloatingActionButton.extended(
                onPressed: widget.controller.uploading ? null : _upload,
                icon: Swap(
                  scale: true,
                  child: widget.controller.uploading
                      ? SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Theme.of(context).colorScheme.onPrimary,
                          ),
                        )
                      : const LineIcon(Glyph.upload),
                ),
                label: Resize(
                  child: Swap(
                    alignment: AlignmentDirectional.centerStart,
                    child: widget.controller.uploading
                        ? Text(context.words.reading, key: const ValueKey('reading'))
                        : Text(context.words.addDocument),
                  ),
                ),
              ),
            ),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: widget.controller.refresh,
          child: CustomScrollView(
            controller: _scroll,
            slivers: [
              SliverToBoxAdapter(child: DownloadCard.toRead(widget.controller.ai)),
              _documents(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _documents() {
    final documents = widget.controller.documents;
    final instead = widget.controller.failed && documents == null
        ? Failure(text: context.words.documentsNotLoaded, onRetry: widget.controller.refresh)
        : documents == null
        ? const Center(child: CircularProgressIndicator())
        : null;
    if (instead != null) return SliverFillRemaining(hasScrollBody: false, child: instead);
    return SliverPadding(
      // Room for the button.
      padding: EdgeInsets.only(
        bottom: documents!.isEmpty
            ? 0
            : (widget.scan == null ? 96 : 164) + MediaQuery.paddingOf(context).bottom,
      ),
      sliver: AnimatedRows(
        items: documents,
        idOf: (d) => d.id,
        row: (context, d) => ReadingWidth(
          child: _DocumentRow(d, onDelete: () => _delete(d), onRetry: () => widget.controller.again(d.id)),
        ),
        empty: SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(32, 32, 32, 112),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LineIcon(Glyph.documents, size: 72, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(height: 16),
                  Text(
                    '${context.words.noDocuments}\n${context.words.noDocumentsHint}',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DocumentRow extends StatefulWidget {
  const _DocumentRow(this.document, {required this.onDelete, required this.onRetry});

  final Document document;
  final Future<void> Function() onDelete;
  final VoidCallback onRetry;

  @override
  State<_DocumentRow> createState() => _DocumentRowState();
}

class _DocumentRowState extends State<_DocumentRow> with Flash {
  @override
  void didUpdateWidget(_DocumentRow old) {
    super.didUpdateWidget(old);
    if (old.document.isWorking && widget.document.status == 'ready') flash();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.document;
    return ListTile(
      contentPadding: const EdgeInsetsDirectional.fromSTEB(20, 6, 8, 6),
      leading: _FileType(d.fileName, working: d.isWorking, done: flashing),
      title: CrossedOut(
        child: Text(
          d.fileName,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textDirection: directionOf(d.fileName),
          textAlign: context.startSide,
        ),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            stateOf(d, context.words),
            style: d.status == 'failed' ? TextStyle(color: Theme.of(context).colorScheme.error) : null,
          ),
          Resize(
            child: d.isWorking
                ? Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: SmoothProgress(d.progress == 0 ? null : d.progress),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (d.status == 'failed')
            Pressing(
              child: IconButton(
                tooltip: context.words.tryAgain,
                onPressed: widget.onRetry,
                icon: const LineIcon(Glyph.retry),
              ),
            ),
          DeleteButton(tooltip: context.words.deleteNamed(d.fileName), onPressed: widget.onDelete),
        ],
      ),
    );
  }
}

/// The state of a document in words.
String stateOf(Document d, L10n words) => switch (d.status) {
  'ready' => d.pageCount == null ? words.ready : words.readyPages(d.pageCount!),
  'failed' => words.say(d.errorMessage ?? english.fileNotRead),
  _ => d.progress == 0 ? words.waiting : words.preparing(((d.progress ?? 0) * 100).floor()),
};

/// The ending of a file. A scan has a name without one.
String _kindOf(String name) {
  final ending = name.split('.').last.toLowerCase();
  return DocumentsController.extensions.contains(ending) ? ending.toUpperCase() : 'SCAN';
}

/// A small page with the type of the file. A light runs over it while the app reads it, and then it shows a check.
class _FileType extends StatefulWidget {
  const _FileType(this.name, {required this.working, required this.done});

  final String name;
  final bool working, done;

  @override
  State<_FileType> createState() => _FileTypeState();
}

class _FileTypeState extends State<_FileType> with SingleTickerProviderStateMixin {
  late final _light = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _run();
  }

  @override
  void didUpdateWidget(_FileType old) {
    super.didUpdateWidget(old);
    if (old.working != widget.working) _run();
  }

  void _run() => widget.working && motion(context) != Duration.zero ? _light.repeat() : _light.reset();

  @override
  void dispose() {
    _light.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const shape = BorderRadius.only(
      topLeft: Radius.circular(6),
      topRight: Radius.circular(16),
      bottomLeft: Radius.circular(6),
      bottomRight: Radius.circular(6),
    );
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: shape,
        child: CustomPaint(
          foregroundPainter: _ReadingLight(_light, colors.marker),
          child: Container(
            width: 44,
            height: 52,
            padding: const EdgeInsets.all(5),
            color: colors.primaryContainer,
            child: Swap(
              fit: StackFit.expand,
              child: widget.done
                  ? const Center(
                      key: ValueKey('done'),
                      child: LineIcon(Glyph.check, active: true, fresh: true),
                    )
                  : FittedBox(
                      alignment: Alignment.bottomLeft,
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _kindOf(widget.name),
                        style: TextStyle(
                          color: colors.onPrimaryContainer,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A band of light that runs down the page, like in a scanner.
class _ReadingLight extends CustomPainter {
  _ReadingLight(this.at, this.color) : super(repaint: at);

  final Animation<double> at;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (at.value == 0) return;
    const height = 18.0;
    final band = Rect.fromLTWH(0, (size.height + height) * at.value - height, size.width, height);
    canvas.drawRect(
      band,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0), color.withValues(alpha: .7)],
        ).createShader(band),
    );
  }

  @override
  bool shouldRepaint(_ReadingLight old) => old.color != color;
}
