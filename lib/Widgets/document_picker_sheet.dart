import 'package:flutter/material.dart';

import '../Pages/documents_screen.dart' show PickedFile, pickDocument, stateOf;
import '../Pages/scan_screen.dart';
import '../Providers/documents.dart';
import '../Providers/paper_reader.dart';
import '../Providers/text_direction.dart';
import 'common.dart';
import 'download_card.dart';
import 'glyphs.dart';
import 'line_icon.dart';
import '../theme.dart';
import '../words.dart';

/// Lets the user pick which documents a chat uses, or add one. An empty result means all documents.
class DocumentPickerSheet extends StatefulWidget {
  const DocumentPickerSheet({
    super.key,
    required this.documents,
    required this.selected,
    this.pick = pickDocument,
    this.scan,
    this.reader = const PhonePaperReader(),
  });

  final DocumentsController documents;
  final List<String> selected;
  final Future<PickedFile?> Function() pick;

  /// Null where the phone has no scanner.
  final ScanPaper? scan;
  final PaperReader reader;

  @override
  State<DocumentPickerSheet> createState() => _DocumentPickerSheetState();
}

class _DocumentPickerSheetState extends State<DocumentPickerSheet> {
  late final _selected = {...widget.selected};
  String? _error; // a snack bar would be hidden behind this sheet

  Future<void> _upload() => _add(() async {
    final file = await widget.pick();
    if (file == null || !mounted) return null;
    return addFile(context, widget.documents, file, reader: widget.reader);
  });

  Future<void> _scan() =>
      _add(() => addScan(context, widget.documents, scan: widget.scan!, reader: widget.reader));

  Future<void> _add(Future<String?> Function() how) async {
    setState(() => _error = null);
    try {
      final id = await how();
      // A chat that uses all documents has the new one anyway.
      if (id != null && mounted && _selected.isNotEmpty) setState(() => _selected.add(id));
    } on Exception catch (e) {
      if (mounted) setState(() => _error = messageOf(e, context.words));
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListenableBuilder(
        listenable: widget.documents,
        builder: (context, _) {
          final documents = widget.documents.documents ?? const <Document>[];
          final uploading = widget.documents.uploading;
          // A deleted document must not keep the chat limited to nothing.
          if (widget.documents.documents case final all? when !widget.documents.failed) {
            _selected.retainAll({for (final d in all) d.id});
          }
          const side = EdgeInsets.symmetric(horizontal: 24);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Everything but the button scrolls, for small screens and large text.
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                      child: Text(
                        context.words.documentsForChat,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    Pressing(
                      enabled: !uploading,
                      child: ListTile(
                        contentPadding: side,
                        leading: uploading
                            ? const SizedBox.square(
                                dimension: 24,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const LineIcon(Glyph.upload),
                        title: Text(uploading ? context.words.reading : context.words.uploadDocument),
                        subtitle: switch (_error) {
                          final error? => Text(
                            error,
                            style: TextStyle(color: Theme.of(context).colorScheme.error),
                          ),
                          null => Text(context.words.fileKinds),
                        },
                        enabled: !uploading,
                        onTap: _upload,
                      ),
                    ),
                    if (widget.scan != null)
                      Pressing(
                        enabled: !uploading,
                        child: ListTile(
                          contentPadding: side,
                          leading: const LineIcon(Glyph.scan),
                          title: Text(context.words.scanPaper),
                          subtitle: Text(context.words.scanPaperHint),
                          enabled: !uploading,
                          onTap: _scan,
                        ),
                      ),
                    DownloadCard.toRead(widget.documents.ai),
                    const Divider(),
                    CheckboxListTile(
                      contentPadding: side,
                      value: _selected.isEmpty,
                      title: Text(context.words.allDocuments),
                      onChanged: (_) => setState(_selected.clear),
                    ),
                    for (final d in documents)
                      CheckboxListTile(
                        contentPadding: side,
                        value: _selected.contains(d.id),
                        title: Text(
                          d.fileName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textDirection: directionOf(d.fileName),
                          textAlign: context.startSide,
                        ),
                        subtitle: d.status == 'ready' ? null : Text(stateOf(d, context.words)),
                        onChanged: d.status == 'ready'
                            ? (on) => setState(() => on! ? _selected.add(d.id) : _selected.remove(d.id))
                            : null,
                      ),
                    if (documents.isEmpty)
                      Padding(padding: const EdgeInsets.all(16), child: Text(context.words.noDocuments)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton(
                  onPressed: () => Navigator.pop(context, _selected.toList()),
                  child: Text(context.words.useDocuments),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
