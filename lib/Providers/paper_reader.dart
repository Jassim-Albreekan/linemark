import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';

import '../rag/pages.dart';
import '../rag/read_pdf.dart';
import '../rag/split.dart';
import '../rag/text.dart';
import 'api_exception.dart';
import 'text_direction.dart';

/// A word that was read from a photo.
class ReadWord {
  ReadWord(this.text, this.sure, this.box);

  String text;

  /// How sure the reader is, from 0 to 100.
  final double sure;

  /// Its place, as a part of the page from 0 to 1. It stays the same when the word is corrected.
  final Rect box;

  /// Whether somebody has to look at it.
  bool open = false;
}

/// One row of words, as it stands on the paper.
class ReadRow {
  ReadRow(this.words, {required this.newParagraph});

  final List<ReadWord> words;
  final bool newParagraph;
}

final _arabic = RegExp(r'\p{Script=Arabic}', unicode: true);
final _latin = RegExp('[A-Za-z]');
final _digit = RegExp(r'\p{Nd}', unicode: true);
final _letterOrDigit = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// Whether a word must be checked by a person. In Arabic text the reader gets numbers wrong without noticing it, and
/// digits such as ٣٠ nearly always. A lonely letter is often one of those; only "و" (and) is a word.
bool isOpen(String word, double sure, {required bool arabicPage}) =>
    _letterOrDigit.hasMatch(word) &&
    (sure < 80 || arabicPage && (_digit.hasMatch(word) || word.length == 1 && word != 'و'));

/// The text of a number that was read twice: with both languages, and [again] only with the English model, which reads
/// numbers between Arabic words much better. It does not know digits such as ٣٠.
String _number(String text, String again, double sure) {
  // Codes such as FL-250 have capital letters. Small ones are a part of the Arabic word beside the number.
  final number = again.contains(RegExp('[0-9]')) && !again.contains(RegExp('[a-z]'));
  if (sure < 60 || !number || text.contains(RegExp('[٠-٩]'))) return text;
  // In Arabic the sign stands left of the number, but comes after it.
  return again.startsWith('%') ? '${again.substring(1)}%' : again;
}

/// One page that was read from a photo.
class ReadPage {
  ReadPage(this.rows) {
    final arabic = hasArabic;
    for (final row in rows) {
      // There a Latin word is often an Arabic one that was read wrong.
      final arabicRow = isRtl(row.words.map((w) => w.text).join(' '));
      for (final w in row.words) {
        w.open = isOpen(w.text, w.sure, arabicPage: arabic) || arabicRow && _latin.hasMatch(w.text);
      }
    }
  }

  final List<ReadRow> rows;

  Iterable<ReadWord> get words => rows.expand((row) => row.words);
  int get openCount => words.where((w) => w.open).length;

  /// Marks every number, because the document is in Arabic.
  void openNumbers() {
    for (final w in words) {
      if (_digit.hasMatch(w.text)) w.open = true;
    }
  }

  bool get hasArabic => words.any((w) => _arabic.hasMatch(w.text));

  /// Whether it has Arabic text and columns. Those are often read wrong, so the user is told.
  bool get looksLikeTable => hasArabic && _hasTable;

  bool get _hasTable {
    final broken = rows.where((row) => _gaps(row.words, .06) >= 2);
    return broken.length >= 3 && broken.length > .3 * rows.length;
  }

  /// How many gaps between the words of a row are wider than this part of the page.
  static int _gaps(Iterable<ReadWord> words, double wide) {
    final boxes = [for (final w in words) w.box]..sort((a, b) => a.left.compareTo(b.left));
    var gaps = 0;
    for (var i = 1; i < boxes.length; i++) {
      if (boxes[i].left - boxes[i - 1].right > wide) gaps++;
    }
    return gaps;
  }

  /// Whether two texts stand side by side, such as Arabic and English in a contract: hardly a word lies over the middle,
  /// and most rows on both sides are full of words. The rows of a table have few words, or wide gaps.
  bool get hasTwoColumns {
    final all = [...words];
    if (all.length < 30) return false;
    var middle = .5, over = all.length;
    for (var x = .35; x <= .65; x += .01) {
      final here = all.where((w) => w.box.left < x + .008 && w.box.right > x - .008).length;
      if (here < over) {
        (middle, over) = (x, here);
      }
    }
    if (over * 60 > all.length) return false;
    bool full(bool Function(ReadWord) side) {
      final lines = rows.map((row) => row.words.where(side)).where((line) => line.isNotEmpty);
      final text = lines.where((line) => line.length >= 4 && _gaps(line, .03) == 0);
      return text.length >= 3 && text.length * 2 >= lines.length;
    }

    return full((w) => w.box.center.dx < middle) && full((w) => w.box.center.dx >= middle);
  }

  /// Saves what the user says about a word. An empty [text] removes it.
  void correct(ReadWord word, String text) => word
    ..text = squeeze(displayText(text))
    ..open = false;

  /// The rows with the place of each word, for finding a line on the photo later.
  List<Printed> get printed => [
    for (final row in rows)
      if (row.words.any((w) => w.text.isNotEmpty))
        (
          text: [
            for (final w in row.words)
              if (w.text.isNotEmpty) w.text,
          ].join(' '),
          words: [for (final w in row.words) ..._places(w)],
        ),
  ];

  /// The text for the search, with the words that nobody has checked.
  List<Block> blocks(int page) {
    final blocks = <Block>[], table = _hasTable;
    var inTable = false;
    for (final row in rows) {
      final words = [
        for (final w in row.words)
          for (final part in w.text.split(' '))
            if (part.isNotEmpty) (part, w.open),
      ];
      if (words.isEmpty) continue;
      // Each row of a table stands alone, so that a source is one row and not the whole table.
      final before = inTable;
      inTable = table && _gaps(row.words, .06) > 0;
      final alone = row.newParagraph || before || inTable;
      if (alone || blocks.isEmpty) blocks.add(Block('', page: page, open: {}));
      final block = blocks.last;
      for (final (i, (text, open)) in words.indexed) {
        // A word with a hyphen goes on in the next row.
        final joined = i == 0 && _hyphen.hasMatch(block.text);
        if (block.text.isNotEmpty && !joined) block.text += ' ';
        block.text += text;
        if (open) block.open.add(block.text.split(' ').length - 1);
      }
    }
    return blocks;
  }
}

/// Nothing, or a line of a table.
final _dirt = RegExp(r'^[|¦_]*$');
final _hyphen = RegExp(r'[A-Za-z]-$');

/// One box for each part of a word, if a correction has a space in it.
List<Rect> _places(ReadWord word) {
  if (word.text.isEmpty) return const [];
  final parts = word.text.split(' '), box = word.box;
  final step = box.width / word.text.length;
  final fromRight = _arabic.hasMatch(word.text);
  var at = 0;
  final places = <Rect>[];
  for (final part in parts) {
    final from = at * step, to = min(box.width, (at + part.length) * step);
    places.add(
      fromRight
          ? Rect.fromLTRB(box.right - to, box.top, box.right - from, box.bottom)
          : Rect.fromLTRB(box.left + from, box.top, box.left + to, box.bottom),
    );
    at += part.length + 1;
  }
  return places;
}

/// Turns the photo of a page into words. Tests use a fake one.
abstract class PaperReader {
  /// Reads a page that [clean] has prepared. [progress] goes from 0 to 1.
  Future<ReadPage> read(Uint8List gray, int width, int height, void Function(double progress) progress);

  /// Ends the reading early. Its result is then worth nothing.
  Future<void> stop();
}

/// Tesseract on Android and Vision on the iPhone, both without internet. The other side is PaperReader.kt or .swift.
class PhonePaperReader implements PaperReader {
  const PhonePaperReader();

  static const _channel = MethodChannel('linemark/paper');

  @override
  Future<ReadPage> read(
    Uint8List gray,
    int width,
    int height,
    void Function(double progress) progress,
  ) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'progress') progress((call.arguments as int) / 100);
    });
    try {
      final page = await _ask(gray, width, height, columns: false);
      return page.hasTwoColumns ? await _ask(gray, width, height, columns: true) : page;
    } finally {
      _channel.setMethodCallHandler(null);
    }
  }

  static Future<ReadPage> _ask(Uint8List gray, int width, int height, {required bool columns}) async {
    final rows = await _channel.invokeListMethod<Object?>('read', {
      'gray': gray,
      'width': width,
      'height': height,
      'columns': columns,
    });
    return ReadPage([
      for (final row in rows ?? const <Object?>[])
        if (_words((row! as List).skip(1), width, height) case final words when words.isNotEmpty)
          ReadRow(words, newParagraph: (row as List).first as bool),
    ]);
  }

  static List<ReadWord> _words(Iterable<Object?> row, int width, int height) => [
    for (final [
          read as String,
          sure as double,
          left as int,
          top as int,
          right as int,
          bottom as int,
          ...again,
        ]
        in row.cast<List<Object?>>())
      if (displayText(
            again.isEmpty ? read : _number(read, again[0]! as String, again[1]! as double),
          ).replaceAll(RegExp(r'\s'), '')
          case final clean when !_dirt.hasMatch(clean))
        ReadWord(clean, sure, Rect.fromLTRB(left / width, top / height, right / width, bottom / height)),
  ];

  @override
  Future<void> stop() => _channel.invokeMethod<void>('stop');
}

/// Takes photos of paper, and gives them as a PDF with one picture for each page. Null if the user closes it.
typedef ScanPaper = Future<Uint8List?> Function();

/// The scanner of this phone. Null where there is none: on Android it is a part of Google Play services.
Future<ScanPaper?> findScanner() async {
  if (!Platform.isAndroid && !Platform.isIOS) return null;
  final there = await PhonePaperReader._channel.invokeMethod<bool>('canScan');
  if (!(there ?? false)) return null;
  return Platform.isIOS ? scanWithApple : scanWithGoogle;
}

/// Apple's scanner does the same as Google's.
Future<Uint8List?> scanWithApple() async {
  try {
    return await PhonePaperReader._channel.invokeMethod<Uint8List>('scan');
  } on PlatformException {
    throw const ApiException('no_scanner', 'The scanner could not start. Allow the camera in the settings.');
  }
}

/// Google's scanner finds the edges of the paper and straightens it. Everything happens on the phone.
Future<Uint8List?> scanWithGoogle([Future<String?> Function() start = _googleScanner]) async {
  final String? path;
  try {
    path = await start();
  } on PlatformException catch (e) {
    // The package has one code for everything.
    if (e.message?.contains('cancelled') ?? false) return null;
    throw const ApiException(
      'no_scanner',
      'The scanner could not start. Connect to the internet once, so the phone can get it.',
    );
  }
  if (path == null) return null;
  final file = File(path);
  final pdf = await file.readAsBytes();
  try {
    await file.delete(); // the only copy must be ours, so that it can be deleted for real
  } on FileSystemException {
    // Android empties this folder some day.
  }
  return pdf;
}

/// Opens Google's scanner. Gives the path of the PDF, or null if the user goes back.
Future<String?> _googleScanner() async {
  final scanner = DocumentScanner(
    options: DocumentScannerOptions(
      documentFormats: const {DocumentFormat.pdf},
      pageLimit: maxPicturePages,
      isGalleryImport: true,
    ),
  );
  try {
    return (await scanner.scanDocument()).pdf?.uri;
  } finally {
    await scanner.close();
  }
}
