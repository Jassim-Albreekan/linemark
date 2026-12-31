import 'dart:convert';
import 'dart:io';

import 'package:linemark/Providers/phone_ai.dart' show searchTokens;
import 'package:linemark/rag/read_file.dart';
import 'package:linemark/rag/split.dart';
import 'package:linemark/rag/text.dart';
import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List fixture(String name) => File('test/files/$name.pdf').readAsBytesSync();
Uint8List bytes(String text) => utf8.encode(text);

Uint8List zipWith(Map<String, List<int>> files) {
  final zip = Archive();
  files.forEach((name, data) => zip.addFile(ArchiveFile(name, data.length, data)));
  return ZipEncoder().encodeBytes(zip);
}

Uint8List word(String body) => zipWith({
  'word/document.xml': utf8.encode(
    '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
    '<w:body>$body</w:body></w:document>',
  ),
});

void main() {
  // Written by scripts/make_golden.py with the Python code that was measured.
  final golden = jsonDecode(File('test/golden/passages.json').readAsStringSync()) as Map<String, dynamic>;

  for (final MapEntry(key: name, :value) in golden.entries.where((e) => e.key != '_texts')) {
    test('$name gives the same passages as the measured Python code', () {
      final text = textOf(File('test/files/$name').readAsBytesSync());
      final expected = value as Map<String, dynamic>;
      expect(text.pages, expected['pages']);
      expect([
        for (final p in split(text.blocks))
          {'sentences': p.sentences, 'pages': p.pages, 'heading': p.heading},
      ], expected['passages']);
    });
  }

  test('search text and language are the same as in Python', () {
    for (final t in golden['_texts'] as List) {
      final text = (t as Map)['text'] as String;
      expect((searchText(text), languageOf(text)), (t['search'], t['language']), reason: text);
    }
  });

  test('reading away from the screen works', () async {
    final read = await readFile(fixture('leave_ar'));
    expect(read.pages, 2);
    expect(read.passages.last.pages.last, 2);
    await expectLater(readFile(bytes('  ')), throwsA(isA<BadFile>()));
  });

  test('Arabic letter shapes, and halves of an emoji', () {
    expect(
      textOf(fixture('shapes_ar')).blocks.first.text,
      'تلتزم الشركة بتسليم المعدات خلال 48 ساعة. لا يجوز إلغاء الطلب بعد التسليم.',
    );
    expect(textOf(fixture('emoji')).blocks.map((b) => b.text), [
      'Well done \u{1f600} team. Open at 8.',
      'أحسنتم \u{1f600} جميعًا في العمل.',
    ]);
    expect(displayText('lone \ud83d half'), 'lone \ufffd half');
  });

  test('a Word table with merged cells, a form field and deleted text', () {
    String cell(String text, [String more = '']) =>
        '<w:tc><w:tcPr>$more</w:tcPr><w:p><w:r><w:t>$text</w:t></w:r></w:p></w:tc>';
    final blocks = textOf(
      word(
        '<w:sdt><w:sdtContent><w:p><w:r><w:t>Form</w:t><w:tab/><w:t>field</w:t></w:r></w:p></w:sdtContent></w:sdt>'
        '<w:p><w:r><w:t>new</w:t></w:r><w:del><w:r><w:delText>old</w:delText></w:r></w:del></w:p>'
        '<w:tbl><w:tr>${cell('City', '<w:vMerge w:val="restart"/>')}${cell('Rate')}</w:tr>'
        '<w:tr>${cell('', '<w:vMerge/>')}${cell('300 SAR')}</w:tr></w:tbl>',
      ),
    ).blocks;
    expect(blocks.map((b) => b.text), ['Form field', 'new', 'City | Rate', 'City | 300 SAR']);
  });

  test('Word text that the reader does not see is not read, and a table inside a table is', () {
    String run(String text, [String look = '']) => '<w:r><w:rPr>$look</w:rPr><w:t>$text</w:t></w:r>';
    final blocks = textOf(
      word(
        '<w:p>${run('Pay to A.')}${run(' Pay to B.', '<w:vanish/>')}${run(' Now.', '<w:vanish w:val="0"/>')}</w:p>'
        '<w:p><w:moveFrom>${run('Old place.')}</w:moveFrom>${run('Text.')}</w:p>'
        '<w:tbl><w:tr><w:tc><w:p>${run('Rent')}</w:p><w:tbl><w:tr><w:tc><w:p>${run('4500')}</w:p></w:tc></w:tr></w:tbl>'
        '</w:tc></w:tr></w:tbl>',
      ),
    ).blocks;
    expect(blocks.map((b) => b.text), ['Pay to A. Now.', 'Text.', 'Rent 4500']);
  });

  test('invisible letters and a line break cannot hide in a name', () {
    expect(cleanName('invoice\u202efdp.docx'), 'invoicefdp.docx');
    expect(cleanName(' a\nb\u061c \u{e0041}.pdf'), 'a b .pdf');
    expect(cleanName('\u200b'), 'Document');
    expect(cleanName('${'x' * 250}.pdf'), hasLength(200));
  });

  for (final (name, encode) in [
    ('utf-8', bytes),
    ('utf-8 with a mark', (String t) => Uint8List.fromList([0xef, 0xbb, 0xbf, ...utf8.encode(t)])),
    (
      'utf-16',
      (String t) => Uint8List.fromList([
        0xff,
        0xfe,
        for (final c in t.codeUnits) ...[c & 255, c >> 8],
      ]),
    ),
  ]) {
    test('a text file in $name', () {
      final blocks = textOf(encode('# الدعم\n\nنحن هنا\nلمساعدتك.\n\n- One\n- Two\n')).blocks;
      expect(
        [for (final b in blocks) (b.text, b.heading)],
        [('الدعم', true), ('نحن هنا لمساعدتك.', false), ('- One', false), ('- Two', false)],
      );
    });
  }

  for (final (name, data, code) in [
    ('a false PDF', bytes('%PDF-1.7 this is not a pdf'), 'unreadable_file'),
    ('a broken Word file', Uint8List.fromList([0x50, 0x4b, 3, 4, 32, 98]), 'unreadable_file'),
    ('a picture', Uint8List.fromList([0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10, 0, 0]), 'unsupported_type'),
    ('only spaces', bytes('   \n '), 'empty_file'),
    ('an Excel file', zipWith({'xl/workbook.xml': utf8.encode('<x/>')}), 'unsupported_type'),
    ('damaged XML', zipWith({'word/document.xml': utf8.encode('<w')}), 'unreadable_file'),
    ('a zip bomb', zipWith({'word/document.xml': Uint8List(60 * 1024 * 1024 + 1)}), 'too_long'),
    ('a Word file that needs too much memory', word('<w:p/>' * 1400000), 'too_long'),
    // Its second part says that it has less than no bytes, so all parts together looked small.
    (
      'a Word file with a false size',
      base64Decode(
        'UEsDBC0AAAAIAAAAAABzRYcJcAAAAJQAAAARAAAAd29yZC9kb2N1bWVudC54bWxFzjEOwjAMBdCroB4AVwwMUcjMNUIS2kh1HNlGgdtTl4HlfVn/D/bDZUovLE1Pb9yauHGbVtXuACStBaOcqZe2d09ijLqfvMAgzp0pFZHaFtzgMs9XwFjbFPxwD8ofy26woeFePViafNgPf1v4/xG+UEsDBC0AAAAAAAAAAACDFtyMAQAAAAEAAAABAAAAeHhQSwECLQAtAAAACAAAAAAAc0WHCXAAAACUAAAAEQAAAAAAAAAAAAAAAAAAAAAAd29yZC9kb2N1bWVudC54bWxQSwECLQAtAAAAAAAAAAAAgxbcjAEAAAD/////AQAMAAAAAAAAAAAAAACfAAAAeAEACAAAAAy7fW6culBLBQYAAAAAAgACAHoAAAC/AAAAAAA=',
      ),
      'unreadable_file',
    ),
    ('too much text', bytes('word ' * (maxTextChars ~/ 5 + 1)), 'too_long'),
    ('a scanned PDF', fixture('scanned'), 'scanned'),
    ('a PDF with a password', fixture('locked'), 'password_protected'),
  ]) {
    test('$name is refused', () {
      expect(() => textOf(data), throwsA(isA<BadFile>().having((e) => e.code, 'code', code)));
    });
  }

  test('sentences', () {
    expect(
      sentencesOf('Go to gate no. 3 first. Use steel, e.g. cables! هل هذا صحيح؟ نعم؛ وهذا أيضًا. The end'),
      [
        'Go to gate no. 3 first.',
        'Use steel, e.g. cables!',
        'هل هذا صحيح؟',
        'نعم؛',
        'وهذا أيضًا.',
        'The end',
      ],
    );
    expect(sentencesOf('1. We open at 8. Then we work.'), ['1. We open at 8.', 'Then we work.']);
  });

  test('every passage fits in the search model, also one full of numbers', () {
    // Found in the emulator: a price list was refused, because each digit is a token of its own.
    final rows = List.generate(
      400,
      (i) => '${7000000000 + i * 7919};${i * 31}.99;2026-01-01;SKU-${i * 104729}',
    );
    final passages = split([Block('9' * 300, heading: true), Block(rows.join('\n'))]);
    expect(passages, isNotEmpty);
    for (final p in passages) {
      expect(mostTokensIn('title: ${p.heading} | text: ${p.content}'), lessThanOrEqualTo(searchTokens));
    }
  });
  test('long and harmful texts are cut, complete and quick', () {
    final time = Stopwatch()..start();
    final text = List.generate(3000, (i) => 'word$i').join(' ');
    final passages = split([Block(text)]);
    expect(passages.expand((p) => p.sentences).join(' '), text);
    expect(passages.every((p) => tokensIn(p.content) <= passageTokens + 1), true);
    expect(split([Block('x' * 10000)]), isNotEmpty);
    expect(split([Block('see a. ' * 100000)]), isNotEmpty);
    split([Block('Go now. ' * 50000, heading: true), Block('Then stop. ' * 50000)]);
    expect(time.elapsed, lessThan(const Duration(seconds: 20)));
  });
}
