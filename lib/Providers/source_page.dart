import 'dart:ui';

import '../rag/pages.dart';
import '../rag/split.dart';
import 'api_exception.dart';
import 'documents.dart';
import 'message_model.dart';

/// The real page behind a source.
class SourcePage {
  const SourcePage({
    this.path,
    this.page = 1,
    this.sizes = const [],
    this.boxes,
    this.unsure = false,
    this.paper = false,
  });

  /// Null if the file is not on this phone.
  final String? path;
  final int page;

  /// The size of every page of the file.
  final List<Size> sizes;

  /// The quoted line, one box for each row. Null if it was not found.
  final List<Rect>? boxes;

  /// Whether the quote was read from a photo, and has a number or word that nobody checked.
  final bool unsure;

  /// Whether the document is a scan. Then there is no file that could be chosen again.
  final bool paper;
}

/// Finds the page behind a source, and the place of the quoted line on it.
Future<SourcePage> sourcePage(DocumentsController documents, Citation c) async {
  Passage? passage;
  try {
    passage = await documents.passageOf(c.chunkId);
  } on ApiException {
    // Deleted, or no internet. The page can still be there.
  }
  // The source has only the words. If they stand there twice, nobody knows which one was meant.
  final places = [
    for (final (i, sentence) in (passage?.sentences ?? const <String>[]).indexed)
      if (sentence == c.quote) i,
  ];
  final unsure = places.any((i) => passage!.open.contains(i)), paper = passage?.paper ?? false;
  final page = c.page, path = await documents.originals.path(c.documentId);
  if (page == null || path == null) return SourcePage(unsure: unsure, paper: paper);
  final rows = await documents.originals.read(c.documentId, page) ?? await _rows(path, page);
  return SourcePage(
    path: path,
    page: page,
    sizes: await _sizes(path),
    boxes: findLine(
      rows,
      c.quote,
      before: places.length == 1 && places.first > 0 ? passage!.sentences[places.first - 1] : '',
    ),
    unsure: unsure,
    paper: paper,
  );
}

// Alone, because a function for another isolate takes everything along that it can see.
Future<List<Printed>> _rows(String path, int page) => onPdf(() => rowsOf(path, page));
Future<List<Size>> _sizes(String path) => onPdf(() => pageSizes(path));
