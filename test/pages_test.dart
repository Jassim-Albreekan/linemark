import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:linemark/rag/pages.dart';
import 'package:linemark/rag/read_file.dart';
import 'package:linemark/rag/split.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  final folder = Directory.systemTemp.createTempSync('pages');
  tearDownAll(() => folder.deleteSync(recursive: true));
  var files = 0;
  String saved(Uint8List pdf) => (File('${folder.path}/${files++}.pdf')..writeAsBytesSync(pdf)).path;

  /// Everything that is printed inside the boxes, read again.
  String below(List<Printed> rows, List<Rect> boxes) => [
    for (final row in rows)
      for (final (i, word) in row.text.split(' ').indexed)
        if (boxes.any((b) => b.contains(row.words[i].center))) word,
  ].join();
  String letters(String text) => text.replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

  var all = 0, found = 0;
  for (final f in Directory('eval/documents').listSync().whereType<File>()) {
    final name = f.uri.pathSegments.last;
    if (!name.endsWith('.pdf')) continue;
    test('the sentences of $name are found on the page', () {
      final text = textOf(f.readAsBytesSync());
      final path = saved(f.readAsBytesSync());
      final pages = {for (var p = 1; p <= text.pages!; p++) p: rowsOf(path, p)};
      var here = 0, missing = 0;
      for (final passage in split(text.blocks)) {
        for (final (i, sentence) in passage.sentences.indexed) {
          if (letters(sentence).isEmpty) continue;
          here++;
          final rows = pages[passage.pages[i]]!;
          final boxes = findLine(rows, sentence, before: i == 0 ? '' : passage.sentences[i - 1]);
          if (boxes == null) {
            missing++;
            continue;
          }
          expect(letters(below(rows, boxes)), letters(sentence));
          expect(boxes.every((b) => b.left >= 0 && b.right <= 1 && b.top >= 0 && b.bottom <= 1), true);
        }
      }
      all += here;
      found += here - missing;
      printOnFailure('$missing of $here not found');
      expect(missing / here, lessThan(.05));
    });
  }
  test('nearly all sentences of all files', () => expect(found / all, greaterThan(.97)));

  test('a line that stands twice is found by the one before it, and never guessed', () {
    final rows = [
      for (final (i, t) in ['Cable 20 m', 'Price 7 dollars.', 'Cable 50 m', 'Price 7 dollars.'].indexed)
        (
          text: t,
          words: [
            for (var w = 0; w < t.split(' ').length; w++) Rect.fromLTWH(.1 + .2 * w, .1 + .1 * i, .15, .05),
          ],
        ),
    ];
    expect(findLine(rows, 'Price 7 dollars.'), null);
    expect(findLine(rows, 'Price 7 dollars.', before: 'Cable 50 m')!.single.top, closeTo(.4, 1e-9));
    expect(findLine(rows, 'Price 7 dollars.', before: 'Cable 99 m'), null);
    expect(findLine(rows, 'Cable 50 m Price 7 dollars.'), hasLength(2));
    expect(findLine(rows, 'Something else'), null);
    expect(findLine(rows, '...'), null);
    // A part of a word is not the word.
    expect(findLine(rows, 'able 20'), null);
  });

  for (final (name, more) in [
    ('a usual page', ''),
    ('a turned page', '/Rotate 90'),
    ('a page that shows only a part', '/CropBox[20 300 460 660]'),
    ('a turned part', '/Rotate 270/CropBox[20 300 460 660]'),
  ]) {
    test('$name: the box is where the print is', () {
      final path = saved(smallPdf(['First line here', 'Second one'], more: more));
      final page = drawPage(path, 1, 400);
      final size = pageSizes(path).single;
      expect(page.width / page.height, closeTo(size.aspectRatio, .01));
      final rows = rowsOf(path, 1);
      final first = findLine(rows, 'First line here')!.single, second = findLine(rows, 'Second one')!.single;
      var inFirst = 0, inSecond = 0, outside = 0;
      for (var y = 0; y < page.height; y++) {
        for (var x = 0; x < page.width; x++) {
          if (page.pixels[(y * page.width + x) * 4] > 100) continue;
          final at = Offset((x + .5) / page.width, (y + .5) / page.height);
          if (first.contains(at)) {
            inFirst++;
          } else if (second.contains(at)) {
            inSecond++;
          } else {
            outside++;
          }
        }
      }
      expect((inFirst > 100, inSecond > 100, outside < 10), (true, true, true), reason: '$outside outside');
    });
  }

  test('only one at a time uses PDFium, and a mistake does not stop the next', () async {
    final times = await Future.wait([for (var i = 0; i < 3; i++) onPdf(_busy)]);
    for (var i = 1; i < 3; i++) {
      expect(times[i].$1, greaterThanOrEqualTo(times[i - 1].$2));
    }
    var asked = false;
    await expectLater(
      onPdf(
        () => 1,
        wanted: () {
          asked = true;
          return false;
        },
      ),
      throwsA(isA<NotWanted>()),
    );
    expect(asked, true);
    await expectLater(onPdf(() => throw const BadFile('unreadable_file')), throwsA(isA<BadFile>()));
    expect(await onPdf(() => 7), 7);
  });

  test('a file that is gone or damaged', () {
    expect(() => drawPage('${folder.path}/none.pdf', 1, 100), throwsA(isA<BadFile>()));
    final path = saved(smallPdf(['One']));
    expect(() => drawPage(path, 2, 100), throwsA(isA<BadFile>()));
  });
}

(int, int) _busy() {
  final start = DateTime.now().microsecondsSinceEpoch;
  sleep(const Duration(milliseconds: 60));
  return (start, DateTime.now().microsecondsSinceEpoch);
}
