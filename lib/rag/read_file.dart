import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'pages.dart';
import 'read_pdf.dart';
import 'split.dart';
import 'text.dart';

// The same rules as backend/app/ingestion/extract.py.
const maxTextChars = 1000000;
const _maxUnpackedBytes = 60 * 1024 * 1024;
const _maxXmlBytes = 8 * 1024 * 1024; // in memory it needs about fifty times as much

/// The file itself is the problem, so trying again does not help.
class BadFile implements Exception {
  const BadFile(this.code, [this.pages = const []]);
  final String code;

  /// The pages that are only pictures of text, for the code `scanned`.
  final List<int> pages;

  String get message => switch (code) {
    'scanned' => 'Some pages of this file are only pictures of text.',
    'too_many_pictures' => 'More than $maxPicturePages pages of this file are only pictures of text.',
    'password_protected' => 'This file has a password. Remove it and try again.',
    'too_many_pages' => 'This file has more than $maxPages pages.',
    'too_long' => 'This file has too much text. Split it into smaller files.',
    'empty_file' => 'This file has no text.',
    'unsupported_type' => 'Only PDF, Word (.docx) and text files work.',
    _ => 'This file is damaged and could not be read.',
  };
}

/// The text of a file in blocks, and its number of pages if it has pages.
typedef FileText = ({List<Block> blocks, int? pages});

/// Reads a file away from the screen, so the app stays smooth.
///
/// [read] has the text of pages that are only pictures. [paper] is for a scan with the camera, see [Passage.paper].
Future<({List<Passage> passages, int? pages})> readFile(
  Uint8List data, {
  Map<int, List<Block>> read = const {},
  bool paper = false,
}) => onPdf(() {
  final text = textOf(data, read: read);
  return (passages: split(text.blocks, paper: paper), pages: text.pages);
});

FileText textOf(Uint8List data, {Map<int, List<Block>> read = const {}}) {
  // The real type, from the content. The file name proves nothing.
  bool startsWith(List<int> bytes) =>
      data.length >= bytes.length &&
      [for (var i = 0; i < bytes.length; i++) data[i] == bytes[i]].every((x) => x);
  final isPdf = startsWith(ascii.encode('%PDF-'));
  final result = isPdf
      ? readPdf(data, read: read)
      : startsWith([0x50, 0x4b, 3, 4])
      ? (blocks: _word(data), pages: null)
      : (blocks: _plain(data), pages: null);
  final blocks = [
    for (final b in result.blocks)
      if (b.text.trim().isNotEmpty) b,
  ];
  if (blocks.isEmpty) {
    if (isPdf && read.isEmpty) throw picturePages([for (var i = 1; i <= result.pages!; i++) i]);
    throw const BadFile('empty_file');
  }
  if (blocks.fold(0, (sum, b) => sum + b.text.length) > maxTextChars) throw const BadFile('too_long');
  return (blocks: blocks, pages: result.pages);
}

// ---- Word --------------------------------------------------------------------------------------------

const _w = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';

/// Reads a Word file. It is a zip with the text in one XML file.
List<Block> _word(Uint8List data) {
  try {
    final zip = ZipDecoder().decodeBytes(data);
    final file = zip.findFile('word/document.xml');
    if (file == null) throw BadFile(zip.isEmpty ? 'unreadable_file' : 'unsupported_type');
    final styles = zip.findFile('word/styles.xml');
    // A tiny zip can unpack to many gigabytes, and can lie about it.
    if (zip.any((f) => f.size < 0)) throw const BadFile('unreadable_file');
    if (file.size + (styles?.size ?? 0) > _maxXmlBytes ||
        zip.length > 5000 ||
        zip.fold(0, (sum, f) => sum + f.size) > _maxUnpackedBytes) {
      throw const BadFile('too_long');
    }
    XmlDocument parse(ArchiveFile f) => XmlDocument.parse(utf8.decode(f.readBytes()!));
    final headings = {
      if (styles != null)
        for (final s in parse(styles).findAllElements('style', namespaceUri: _w))
          if (RegExp('^(heading|title)', caseSensitive: false).hasMatch(_value(s, 'name') ?? ''))
            s.getAttribute('styleId', namespaceUri: _w),
    };
    final body = parse(file).rootElement.getElement('body', namespaceUri: _w)!;
    return _blocks(body, headings).toList();
  } on BadFile {
    rethrow;
  } catch (_) {
    throw const BadFile('unreadable_file'); // damaged files cause many kinds of errors
  }
}

/// The value of a setting in the XML of Word.
String? _value(XmlElement? e, String name) =>
    e?.getElement(name, namespaceUri: _w)?.getAttribute('val', namespaceUri: _w);

Iterable<Block> _blocks(XmlElement parent, Set<String?> headings) sync* {
  for (final e in parent.childElements) {
    switch (e.name.local) {
      case 'p':
        final style = _value(e.getElement('pPr', namespaceUri: _w), 'pStyle');
        yield Block(squeeze(displayText(_textIn(e))), heading: style != null && headings.contains(style));
      case 'tbl':
        yield* _rows(e);
      case 'sdt' || 'sdtContent': // a form field around normal text
        yield* _blocks(e, headings);
    }
  }
}

/// One block for each row. A cell that is merged with the one above has the text of that one.
Iterable<Block> _rows(XmlElement table) sync* {
  var above = <int, String>{};
  for (final row in table.findElements('tr', namespaceUri: _w)) {
    final cells = <int, String>{};
    var column = 0;
    for (final cell in row.findElements('tc', namespaceUri: _w)) {
      final info = cell.getElement('tcPr', namespaceUri: _w);
      final merge = info?.getElement('vMerge', namespaceUri: _w);
      final continues = merge != null && merge.getAttribute('val', namespaceUri: _w) != 'restart';
      cells[column] = continues
          ? above[column] ?? ''
          : squeeze(_blocks(cell, const {}).map((b) => b.text).join(' '));
      column += int.tryParse(_value(info, 'gridSpan') ?? '') ?? 1;
    }
    above = cells;
    yield Block(displayText({...cells.values}.where((c) => c.isNotEmpty).join(' | ')));
  }
}

/// Somebody can hide a sentence in Word. The AI must not read what the user cannot see.
bool _isHidden(XmlElement run) {
  final mark = run.getElement('rPr', namespaceUri: _w)?.getElement('vanish', namespaceUri: _w);
  return mark != null && !const {'0', 'false', 'off'}.contains(mark.getAttribute('val', namespaceUri: _w));
}

/// All text inside a piece of XML, without what Word hides or has deleted.
String _textIn(XmlElement e) => e.childElements
    .map(
      (c) => switch (c.name.local) {
        't' => c.innerText,
        'tab' || 'br' || 'cr' => ' ',
        'noBreakHyphen' => '-',
        'r' when _isHidden(c) => '',
        'del' || 'moveFrom' || 'drawing' || 'pict' || 'object' || 'AlternateContent' || 'pPr' || 'rPr' => '',
        _ => _textIn(c),
      },
    )
    .join();

// ---- Text and Markdown -------------------------------------------------------------------------------

final listItem = RegExp(r'^(?:[•●▪◦*–-]|\(?[\d٠-٩]{1,2}[.)-])\s');
final _ruler = RegExp(r'^[|:\-\s=]+$');
final _heading = RegExp(r'^#{1,6}\s+(.+)');

/// Cuts these characters from both ends.
String _strip(String text, String chars) {
  var from = 0, to = text.length;
  while (from < to && chars.contains(text[from])) {
    from++;
  }
  while (to > from && chars.contains(text[to - 1])) {
    to--;
  }
  return text.substring(from, to);
}

/// Text files are UTF-8, or UTF-16 with a mark at the start. Anything else is refused.
String _decode(Uint8List data) {
  final String text;
  try {
    if (data.length >= 2 && (data[0] == 0xff && data[1] == 0xfe || data[0] == 0xfe && data[1] == 0xff)) {
      if (data.length.isOdd) throw const FormatException();
      final view = ByteData.sublistView(data);
      final order = data[0] == 0xff ? Endian.little : Endian.big;
      text = String.fromCharCodes([for (var i = 2; i < data.length; i += 2) view.getUint16(i, order)]);
    } else {
      text = utf8.decode(data);
    }
  } on FormatException {
    throw const BadFile('unsupported_type');
  }
  if (text.contains('\x00')) throw const BadFile('unsupported_type');
  return text;
}

/// Reads a text or Markdown file: headings, paragraphs and simple tables.
List<Block> _plain(Uint8List data) {
  final text = _decode(data);
  if (text.length > maxTextChars) throw const BadFile('too_long');
  final blocks = <(List<String>, bool)>[]; // lines, is it a heading
  var fresh = true;
  for (var line in displayText(text.replaceAll('\r\n', '\n').replaceAll('\t', ' ')).split('\n')) {
    line = line.trim();
    final heading = _heading.firstMatch(line);
    if (line.isEmpty || _ruler.hasMatch(line)) {
      fresh = true; // the ruler belongs to a Markdown table
    } else if (heading != null) {
      blocks.add(([_strip(heading[1]!, '# ')], true));
      fresh = true;
    } else if (fresh || listItem.hasMatch(line) || line.startsWith('|')) {
      blocks.add(([line.startsWith('|') ? _strip(line, '| ') : line], false));
      fresh = false;
    } else {
      blocks.last.$1.add(line);
    }
  }
  return [for (final (lines, heading) in blocks) Block(lines.join(' '), heading: heading)];
}
