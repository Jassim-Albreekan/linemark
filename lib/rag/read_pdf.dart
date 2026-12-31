import 'dart:ffi';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:ffi/ffi.dart';
import 'package:pdfium_flutter/pdfium_flutter.dart';

import 'read_file.dart';
import 'split.dart';
import 'text.dart';

// The same rules as backend/app/ingestion/extract.py. That file explains the measurements.
const maxPages = 300;

/// Reading a picture takes seconds for each page, and somebody has to check it.
const maxPicturePages = 20;

BadFile picturePages(List<int> pages) =>
    BadFile(pages.length > maxPicturePages ? 'too_many_pictures' : 'scanned', pages);

/// A line of the text of a page.
class PrintedLine {
  PrintedLine(this.text, this.size, this.left, this.right, this.y, this.rows);
  final String text;
  final double size, left, right, y;

  /// The place of every word. On a PDF page y grows upwards, so here the top is the smaller number.
  final List<Row> rows;
}

class _Char {
  _Char(this.text, this.x, this.y, this.box, this.size);
  String text;
  final double x; // start of the letter on its line
  final double y; // height of the line it stands on
  final Rect box;
  final double size;

  double get left => box.left;
  double get right => box.right;

  bool get isMark => _mark.hasMatch(text);
  bool get isSpace => text.trim().isEmpty;
  bool startsWith(_Char other) => x == other.x && y == other.y;
}

final _mark = RegExp(r'^\p{Mn}', unicode: true);
final _rtl = RegExp(
  r'^[\u05be\u05c0\u05c3\u05d0-\u05f4\u0608\u060b\u060d\u061b-\u064a\u066d-\u066f\u0671-\u06d5\u06e5\u06e6\u06ee\u06ef\u06fa-\u070d\u0710\u0712-\u072f\u074d-\u07a5\u0860-\u08c9\ufb1d\ufb1f-\ufd3d\ufd50-\ufdfc\ufe70-\ufefc]',
);
final _digit = RegExp(r'^[0-9²³¹\u0660-\u0669\u066b\u066c\u06f0-\u06f9]');
final _ltr = RegExp(r'^\p{L}', unicode: true);

FileText readPdf(Uint8List data, {Map<int, List<Block>> read = const {}}) => using((arena) {
  final pdfium = getPdfium()..FPDF_InitLibrary();
  pdfium.FPDF_GetLastError(); // finds the function now. Doing that after an error would erase the error on Windows
  final memory = arena<Uint8>(data.length)..asTypedList(data.length).setAll(0, data);
  final document = pdfium.FPDF_LoadMemDocument(memory.cast(), data.length, nullptr);
  if (document == nullptr) {
    throw BadFile(pdfium.FPDF_GetLastError() == FPDF_ERR_PASSWORD ? 'password_protected' : 'unreadable_file');
  }
  try {
    final count = pdfium.FPDF_GetPageCount(document);
    if (count <= 0) throw const BadFile('unreadable_file');
    if (count > maxPages) throw const BadFile('too_many_pages');
    final pages = <List<PrintedLine>>[], pictures = <int>[];
    var room = maxTextChars; // checked before each page is read, because reading is slow
    for (var i = 0; i < count; i++) {
      final page = pdfium.FPDF_LoadPage(document, i);
      if (page == nullptr) throw const BadFile('unreadable_file');
      try {
        final lines = pageLines(pdfium, page, room, arena);
        final letters = lines.fold(0, (sum, line) => sum + line.text.length);
        room -= letters;
        final picture = letters < 20 && _isMostlyImage(pdfium, page, arena);
        if (picture && !read.containsKey(i + 1)) pictures.add(i + 1);
        pages.add(lines);
      } finally {
        pdfium.FPDF_ClosePage(page);
      }
    }
    if (pictures.isNotEmpty) throw picturePages(pictures);
    final sizes = <int, int>{};
    for (final line in pages.expand((lines) => lines)) {
      sizes.update(line.size.round(), (n) => n + line.text.length, ifAbsent: () => line.text.length);
    }
    final body = _mostCommon(sizes) ?? 0;
    return (
      blocks: [for (final (i, lines) in pages.indexed) ...read[i + 1] ?? _joinLines(lines, i + 1, body)],
      pages: count,
    );
  } finally {
    pdfium.FPDF_CloseDocument(document);
  }
});

K? _mostCommon<K>(Map<K, int> counts) {
  K? best;
  for (final MapEntry(:key, :value) in counts.entries) {
    if (best == null || value > counts[best]!) best = key;
  }
  return best;
}

double _median(List<double> values) {
  final v = [...values]..sort();
  final middle = v.length ~/ 2;
  return v.length.isOdd ? v[middle] : (v[middle - 1] + v[middle]) / 2;
}

/// Whether one picture covers a large part of the page. Then it is probably a scan.
bool _isMostlyImage(PDFium pdfium, FPDF_PAGE page, Arena arena) {
  final area = pdfium.FPDF_GetPageWidthF(page) * pdfium.FPDF_GetPageHeightF(page);
  final left = arena<Float>(), bottom = arena<Float>(), right = arena<Float>(), top = arena<Float>();
  bool large(FPDF_PAGEOBJECT object, int depth) {
    switch (pdfium.FPDFPageObj_GetType(object)) {
      case FPDF_PAGEOBJ_IMAGE:
        return pdfium.FPDFPageObj_GetBounds(object, left, bottom, right, top) != 0 &&
            (right.value - left.value) * (top.value - bottom.value) > 0.4 * area;
      case FPDF_PAGEOBJ_FORM when depth < 3:
        final count = pdfium.FPDFFormObj_CountObjects(object);
        return Iterable.generate(
          max(count, 0),
        ).any((i) => large(pdfium.FPDFFormObj_GetObject(object, i as int), depth + 1));
    }
    return false;
  }

  final count = pdfium.FPDFPage_CountObjects(page);
  return Iterable<int>.generate(count).any((i) => large(pdfium.FPDFPage_GetObject(page, i), 1));
}

/// The lines of a page, built from the place of every letter. The order inside a PDF is often wrong for Arabic.
List<PrintedLine> pageLines(PDFium pdfium, FPDF_PAGE page, int room, Arena arena) {
  final textPage = pdfium.FPDFText_LoadPage(page);
  if (textPage == nullptr) throw const BadFile('unreadable_file');
  final chars = <_Char?>[]; // null marks the end of a line
  try {
    final count = pdfium.FPDFText_CountChars(textPage);
    if (count > room) throw const BadFile('too_long');
    final x = arena<Double>(), y = arena<Double>();
    final box = arena<FS_RECTF>(), matrix = arena<FS_MATRIX>();
    for (var i = 0; i < count; i++) {
      var code = pdfium.FPDFText_GetUnicode(textPage, i);
      if (code == 0x02 || code == 0xFFFE) code = 0x2d; // PDFium's own sign for a hyphen at the end of a line
      final before = chars.lastOrNull;
      if (_isHalf(code) && before != null && _isHalf(before.text.codeUnitAt(0)) && before.text.length == 1) {
        // The other half of an emoji. PDFium on Windows returns two, in Arabic text the second one first.
        final other = before.text.codeUnitAt(0), high = min(code, other), low = max(code, other);
        if (high < 0xDC00 && low >= 0xDC00) {
          before.text = String.fromCharCodes([high, low]);
          continue;
        }
      }
      if (code == 10 || code == 13) {
        chars.add(null);
        continue;
      }
      pdfium.FPDFText_GetCharOrigin(textPage, i, x, y);
      pdfium.FPDFText_GetLooseCharBox(textPage, i, box);
      pdfium.FPDFText_GetMatrix(textPage, i, matrix);
      // The size as printed: many programs write a larger font and scale it down.
      final m = matrix.ref;
      final size = pdfium.FPDFText_GetFontSize(textPage, i) * sqrt(m.c * m.c + m.d * m.d);
      final letter = String.fromCharCode(code);
      final place = box.ref;
      // Some fonts claim much more height than their letters have. The marker must not cover the next row.
      final upright = m.b.abs() + m.c.abs() < .01 * m.d.abs();
      final low = upright ? max(place.bottom, y.value - .35 * size) : place.bottom;
      final high = upright ? min(place.top, y.value + size) : place.top;
      final area = Rect.fromLTRB(place.left, low, place.right, max(low, high));
      chars.add(_Char(letter, x.value, y.value, area, size == 0 ? 1 : size));
    }
  } finally {
    pdfium.FPDFText_ClosePage(textPage);
  }

  if (chars.any((c) => c != null && _rtl.hasMatch(c.text))) {
    return _linesByPosition([
      for (final c in chars)
        if (c != null && !c.isSpace) c,
    ]);
  }
  // Without Arabic, PDFium's own order is right, also for pages with several columns.
  final lines = <PrintedLine>[];
  var current = <_Char>[];
  for (final c in [...chars, null]) {
    if (c != null) {
      current.add(c);
    } else if (current.isNotEmpty) {
      lines.add(_makeLine(current.map((c) => c.text).join(), _rowsIn(current), current));
      current = [];
    }
  }
  return lines;
}

/// Half of a character that needs two codes, such as an emoji.
bool _isHalf(int code) => code >= 0xD800 && code < 0xE000;

/// One printed row. The boxes belong to `text.split(' ')`.
typedef Row = ({String text, List<Rect> words});

/// The words of [chars], which are in reading order. A word with a hyphen can go on in the next row.
List<Row> _rowsIn(List<_Char> chars) {
  final rows = <List<(String, Rect)>>[];
  _Char? last;
  for (final c in chars) {
    if (!c.isSpace) {
      final newRow = last == null || c.left < last.left && (c.y - last.y).abs() > .5 * c.size;
      if (newRow) rows.add([]);
      if (newRow || last.isSpace) {
        rows.last.add((c.text, c.box));
      } else {
        final (text, box) = rows.last.last;
        rows.last.last = (text + c.text, box.expandToInclude(c.box));
      }
    }
    if (!c.isSpace || last != null) last = c.isSpace ? _Char(' ', last!.x, last.y, last.box, last.size) : c;
  }
  return [for (final words in rows) _row(words)];
}

Row _row(List<(String, Rect)> words) {
  final clean = [
    for (final (text, box) in words)
      if (displayText(text).replaceAll(' ', '') case final word when word.isNotEmpty) (word, box),
  ];
  return (text: clean.map((w) => w.$1).join(' '), words: [for (final (_, box) in clean) box]);
}

PrintedLine _makeLine(String text, List<Row> rows, List<_Char> chars) {
  var visible = [...chars.where((c) => !c.isSpace)];
  if (visible.isEmpty) visible = chars;
  final sizes = <int, int>{}; // in tenths
  for (final c in visible) {
    sizes.update((c.size * 10).round(), (n) => n + 1, ifAbsent: () => 1);
  }
  return PrintedLine(
    squeeze(displayText(text)),
    _mostCommon(sizes)! / 10,
    visible.map((c) => c.left).reduce(min),
    visible.map((c) => c.right).reduce(max),
    _median([for (final c in visible) c.y]),
    rows,
  );
}

/// Rebuilds the reading order from where each letter stands on the page.
///
/// PDFs store letters in the order they were drawn. For Arabic that is often left to right, and PDFium then
/// returns some words reversed.
/// Known limit: a row is read across the whole page, so two Arabic columns side by side get mixed. Split at
/// wide gaps if real files need it.
List<PrintedLine> _linesByPosition(List<_Char> chars) {
  // Marks (and letters that share a shape with one) can stand above or below the line, so they join last.
  final marked = {
    for (final c in chars)
      if (c.isMark) (c.x, c.y),
  };
  bool isMarked(_Char c) => marked.contains((c.x, c.y));
  final lines = <List<_Char>>[];
  final sorted = _stableSort(chars, (a, b) {
    final (ma, mb) = (isMarked(a), isMarked(b));
    return ma != mb ? (ma ? 1 : -1) : b.y.compareTo(a.y);
  });
  for (final c in sorted) {
    if (isMarked(c) && lines.isNotEmpty) {
      _nearest(lines, (line) => (line.first.y - c.y).abs()).add(c);
    } else if (lines.isNotEmpty && (lines.last.first.y - c.y).abs() < 0.4 * c.size) {
      lines.last.add(c);
    } else {
      lines.add([c]);
    }
  }
  return [
    for (final line in lines)
      if (_readLine(line) case (final text, final row)) _makeLine(text, [row], line),
  ];
}

T _nearest<T>(Iterable<T> items, double Function(T) distance) =>
    items.reduce((a, b) => distance(b) < distance(a) ? b : a);

/// Dart's own sort may swap equal items.
List<_Char> _stableSort(List<_Char> chars, int Function(_Char, _Char) compare) {
  final numbered = [...chars.indexed]
    ..sort((a, b) {
      final order = compare(a.$2, b.$2);
      return order != 0 ? order : a.$1.compareTo(b.$1);
    });
  return [for (final (_, c) in numbered) c];
}

const _narrow = 'اأإآلبتثنيئ', _wide = 'سشصضطظ';

/// One printed row, turned into text in reading order, and the place of each word.
(String, Row) _readLine(List<_Char> chars) {
  final marks = [...chars.where((c) => c.isMark)];
  // Several letters can share one shape (لا, ريال) and then one start. PDFium splits the box between them.
  final letters = _stableSort([...chars.where((c) => !c.isMark)], (a, b) {
    final order = a.x.compareTo(b.x);
    return order != 0 ? order : a.left.compareTo(b.left);
  });
  if (letters.isEmpty) return ('', _row(const []));
  final cells = <String>[]; // one per letter, from left to right as printed
  final boxes = <Rect>[]; // one per cell
  final places = <(int, double)>[]; // which cell stands where, for the marks
  _Char? previous;
  for (final c in letters) {
    if (previous != null &&
        c.x == previous.x &&
        c.left == previous.left &&
        (previous.text == 'ل' || c.text == 'ل')) {
      cells.last = 'ل${previous.text == 'ل' ? c.text : previous.text}'; // no split boxes: lam comes first
      boxes.last = boxes.last.expandToInclude(c.box);
      previous = c;
      continue;
    }
    if (previous != null) {
      final p = previous;
      // A mark such as the tanween in "أسبوعًا" can stand between two letters. That is not a gap.
      var end = p.right;
      for (final m in marks) {
        final middle = (m.left + m.right) / 2;
        if (p.right <= middle && middle <= c.left) end += m.right - m.left;
      }
      if (marks.any((m) => m.startsWith(p))) {
        // Chrome's PDFs give the box of the mark here, not of the letter, so use a usual letter width.
        final width = _narrow.contains(p.text)
            ? 0.27
            : _wide.contains(p.text)
            ? 0.8
            : 0.5;
        end = max(end, p.x + width * p.size);
      }
      // Measured: letters of one word are up to 0.17 of the font size apart, words at least 0.28.
      if (c.left - end > 0.22 * c.size) {
        cells.add(' ');
        boxes.add(Rect.zero);
      }
    }
    places.add((cells.length, (c.left + c.right) / 2));
    cells.add(c.text);
    boxes.add(c.box);
    previous = c;
  }
  for (final mark in marks) {
    final (at, _) = _nearest(places, (p) => (p.$2 - (mark.left + mark.right) / 2).abs());
    cells[at] += mark.text;
  }
  final order = _readingOrder(cells);
  final words = <(String, Rect)>[];
  var fresh = true;
  for (final i in order) {
    final space = cells[i] == ' ';
    if (!space && fresh) {
      words.add((cells[i], boxes[i]));
    } else if (!space) {
      words.last = (words.last.$1 + cells[i], words.last.$2.expandToInclude(boxes[i]));
    }
    fresh = space;
  }
  return (_turnBrackets(order.map((i) => cells[i]).join()), _row(words));
}

/// What a character is for the reading direction: R right to left, L left to right, N digit, or a sign.
String _kind(String cell) {
  if (_rtl.hasMatch(cell)) return 'R';
  if (_digit.hasMatch(cell)) return 'N';
  if (_ltr.hasMatch(cell)) return 'L';
  final c = cell[0];
  return '.,:/-'.contains(c)
      ? 's'
      : '%٪'.contains(c)
      ? '%'
      : r'$€£#+'.contains(c)
      ? r'$'
      : '_';
}

/// Pieces that run left to right inside Arabic: "Atlas HR", "FL-250", "9:00", "15%".
final _ltrPiece = RegExp(r'N*L(?:[LNs%$_]*[LN%])?|[$]?N(?:s?N)*[%$]?');
final _rtlPiece = RegExp(r'R(?:[RNs%$_]*[RN])?');

/// Which cell comes first, second and so on.
List<int> _readingOrder(List<String> cells) {
  final kinds = cells.map(_kind).join();
  int count(String kind) => kind.allMatches(kinds).length;
  final all = [for (var i = 0; i < cells.length; i++) i];
  if (count('R') >= count('L')) return _rtlPart(all, kinds);
  final out = <int>[];
  var done = 0;
  for (final m in _rtlPiece.allMatches(kinds)) {
    out
      ..addAll(all.sublist(done, m.start))
      ..addAll(_rtlPart(all.sublist(m.start, m.end), m[0]!));
    done = m.end;
  }
  return [...out, ...all.sublist(done)];
}

/// Turns brackets that open the wrong way.
String _turnBrackets(String text) {
  for (final pair in ['()', '[]', '«»']) {
    // Some PDFs name the bracket by its shape, others by its meaning. Turn them if they open the wrong way.
    final opening = text.indexOf(pair[0]), closing = text.indexOf(pair[1]);
    if (closing >= 0 && (opening < 0 || closing < opening)) {
      text = [
        for (final c in text.split(''))
          c == pair[0]
              ? pair[1]
              : c == pair[1]
              ? pair[0]
              : c,
      ].join();
    }
  }
  return text;
}

/// Puts a right-to-left part in reading order. Numbers and Latin words inside it keep their own.
List<int> _rtlPart(List<int> cells, String kinds) {
  final pieces = <List<int>>[];
  var done = 0;
  for (final m in _ltrPiece.allMatches(kinds)) {
    pieces
      ..addAll([
        for (final cell in cells.sublist(done, m.start)) [cell],
      ])
      ..add(cells.sublist(m.start, m.end));
    done = m.end;
  }
  pieces.addAll([
    for (final cell in cells.sublist(done)) [cell],
  ]);
  return [...pieces.reversed.expand((piece) => piece)];
}

final _endsWithHyphen = RegExp(r'[A-Za-z]-$');

/// Joins wrapped lines back into paragraphs. A line that ends early ends its paragraph.
List<Block> _joinLines(List<PrintedLine> lines, int page, int body) {
  lines = [...lines.where((line) => line.text.isNotEmpty)];
  if (lines.isEmpty) return const [];
  final width = lines.map((l) => l.right).reduce(max) - lines.map((l) => l.left).reduce(min);
  final steps = [
    for (var i = 1; i < lines.length; i++)
      if (lines[i - 1].y > lines[i].y) lines[i - 1].y - lines[i].y,
  ];
  final usualStep = steps.isEmpty ? 0 : _median(steps);
  final blocks = <Block>[];
  PrintedLine? previous;
  for (final line in lines) {
    final heading = line.size >= 1.15 * body && line.text.length <= 150;
    final wrapped =
        previous != null &&
        blocks.last.heading == heading &&
        (previous.size - line.size).abs() < 0.6 &&
        previous.right - previous.left > 0.8 * width &&
        previous.y - line.y < 1.35 * usualStep &&
        !listItem.hasMatch(line.text);
    if (wrapped) {
      final last = blocks.last;
      last.text += (_endsWithHyphen.hasMatch(last.text) ? '' : ' ') + line.text;
    } else {
      blocks.add(Block(line.text, page: page, heading: heading));
    }
    previous = line;
  }
  return blocks;
}
