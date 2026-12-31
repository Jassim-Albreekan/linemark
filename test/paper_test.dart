import 'dart:math';

import 'package:linemark/Providers/paper_reader.dart';
import 'package:linemark/rag/clean.dart';
import 'package:linemark/rag/split.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

ReadWord word(String text, {double sure = 96, int x = 0, int y = 0}) =>
    ReadWord(text, sure, Rect.fromLTWH(.1 + .1 * x, .1 + .1 * y, .08, .03));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a page with a shadow gets even paper, and the letters stay dark', () {
    const w = 400, h = 300;
    final photo = Uint8List(w * h * 4);
    bool ink(int x, int y) => y % 40 > 30 && x % 8 < 3 && x > 40 && x < 360;
    final noise = Random(1);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        // Bright at the left, half as bright at the right.
        final light = 240 * (1 - .5 * x / w);
        final v = (ink(x, y) ? light * .25 : light) + noise.nextInt(9) - 4;
        photo.fillRange((y * w + x) * 4, (y * w + x) * 4 + 4, v.round().clamp(0, 255));
      }
    }
    final page = clean(photo, w, h);
    expect(page.length, w * h);
    for (final x in [60, 200, 340]) {
      expect(page[20 * w + x], greaterThan(225), reason: 'paper at $x');
      expect(page[36 * w + x ~/ 8 * 8 + 1], lessThan(120), reason: 'ink at $x');
    }
  });

  test('an empty or tiny page does not break it', () {
    expect(clean(Uint8List.fromList(List.filled(3 * 5 * 4, 200)), 3, 5), everyElement(255));
    expect(clean(Uint8List(4), 1, 1), hasLength(1));
  });

  test('what has to be checked', () {
    expect(isOpen('21', 97, arabicPage: true), true);
    expect(isOpen('٢١', 97, arabicPage: true), true);
    expect(isOpen('21', 96, arabicPage: false), false);
    expect(isOpen('crane', 79, arabicPage: false), true);
    expect(isOpen('الرافعة', 81, arabicPage: true), false);
    expect(isOpen('—', 20, arabicPage: false), false, reason: 'nothing to check in a sign');
    expect(isOpen('ه', 97, arabicPage: true), true, reason: 'that is how a \u0665 (5) is read');
    expect(isOpen('و', 97, arabicPage: true), false, reason: 'the word "and"');
  });

  test('open words are known, whatever the page says about itself', () {
    final page = ReadPage([
      ReadRow([word('السعر'), word('21', x: 1), word('ريال', x: 2, sure: 40)], newParagraph: true),
    ]);
    expect([for (final w in page.rows.single.words) w.open], [false, true, true]);
    final english = ReadPage([
      ReadRow([word('Price'), word('21', x: 1)], newParagraph: true),
    ]);
    expect(english.openCount, 0);
  });

  test('rows become paragraphs, and a sentence knows its open words', () {
    final page = ReadPage([
      ReadRow([word('The'), word('crane'), word('lifts'), word('8', sure: 50)], newParagraph: true),
      ReadRow([word('tons.'), word('Wear'), word('a'), word('hel-')], newParagraph: false),
      ReadRow([word('met.')], newParagraph: false),
      ReadRow([word('1.'), word('Second'), word('part.', sure: 30)], newParagraph: true),
    ]);
    final blocks = page.blocks(3);
    expect([for (final b in blocks) b.text], ['The crane lifts 8 tons. Wear a hel-met.', '1. Second part.']);
    final passage = split(blocks).single;
    expect(passage.sentences, ['The crane lifts 8 tons.', 'Wear a hel-met.', '1. Second part.']);
    expect(passage.open, {0, 2});
    expect(passage.pages, [3, 3, 3]);
  });

  test('the overlap of two passages keeps its open sentences', () {
    final long = Block('${'word ' * 150}end. Short 7.', page: 1, open: {152});
    final more = Block('${'more ' * 150}end.', page: 1);
    final passages = split([long, more]);
    expect(passages.length, greaterThan(1));
    for (final p in passages) {
      for (final (i, s) in p.sentences.indexed) {
        expect(p.open.contains(i), s == 'Short 7.', reason: s);
      }
    }
    expect(passages.where((p) => p.open.isNotEmpty), hasLength(2));
  });

  test('a corrected word keeps its place, also when it becomes two', () {
    final w = word('2l', x: 1, sure: 40);
    final page = ReadPage([
      ReadRow([word('Price'), w], newParagraph: true),
    ]);
    page.correct(w, '21');
    expect((w.text, w.open, page.openCount), ('21', false, 0));
    page.correct(w, ' 21  dollars ');
    final printed = page.printed.single;
    expect(printed.text, 'Price 21 dollars');
    expect(printed.words, hasLength(3));
    expect(printed.words[1].left, closeTo(.2, 1e-9));
    expect(printed.words[2].right, closeTo(.28, 1e-9));
    expect(printed.words[1].right, lessThan(printed.words[2].left));
    page.correct(w, '  ');
    expect(page.printed.single.text, 'Price', reason: 'dirt that was read as a word');
  });

  test('an Arabic word that becomes two runs from the right', () {
    final w = word('سعر21', x: 1);
    final page = ReadPage([
      ReadRow([w], newParagraph: true),
    ]);
    page.correct(w, 'سعر 21');
    final [first, second] = page.printed.single.words;
    expect(first.left, greaterThan(second.right));
  });

  test('a page that looks like a table with Arabic', () {
    ReadRow row(int y, List<(String, double)> cells) => ReadRow([
      for (final (text, x) in cells) ReadWord(text, 96, Rect.fromLTWH(x, .1 + .05 * y, .08, .03)),
    ], newParagraph: true);
    final table = ReadPage([
      for (var i = 0; i < 6; i++) row(i, [('رافعة', .8), ('1${i}00', .5), ('2${i}00', .2)]),
    ]);
    expect(table.looksLikeTable, true);
    final text = ReadPage([
      for (var i = 0; i < 6; i++)
        row(i, [('يحصل', .8), ('الموظف', .71), ('على', .62), ('21', .53), ('يوم', .44), ('عمل', .35)]),
    ]);
    expect(text.looksLikeTable, false);
    final english = ReadPage([
      for (var i = 0; i < 6; i++) row(i, [('Crane', .2), ('1${i}00', .5), ('2${i}00', .8)]),
    ]);
    expect(english.looksLikeTable, false);
  });

  test('every row of a table is a sentence of its own, so the marker lies on one row', () {
    ReadRow row(int y, List<(String, double)> cells) => ReadRow([
      for (final (text, x) in cells) ReadWord(text, 96, Rect.fromLTWH(x, .1 + .05 * y, .08, .03)),
    ], newParagraph: y == 0);
    final page = ReadPage([
      row(0, [('Prices', .1), ('of', .19), ('2027', .28)]),
      for (var i = 1; i < 6; i++) row(i, [('Crane$i', .1), ('1${i}00', .5), ('2${i}00', .8)]),
      row(6, [('Without', .1), ('tax.', .19)]),
    ]);
    expect(split(page.blocks(1)).single.sentences, [
      'Prices of 2027',
      for (var i = 1; i < 6; i++) 'Crane$i 1${i}00 2${i}00',
      'Without tax.',
    ]);
  });

  test('a Latin word in an Arabic row is often an Arabic one that was read wrong', () {
    final page = ReadPage([
      ReadRow([word('شركة'), word('صقر'), word('sai'), word('لتأجير')], newParagraph: true),
      ReadRow([word('Falcon'), word('rents'), word('machines'), word('صقر')], newParagraph: true),
    ]);
    expect(
      [
        for (final w in page.words)
          if (w.open) w.text,
      ],
      ['sai'],
    );
  });

  group('the reader of the phone', () {
    const channel = MethodChannel('linemark/paper');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('gets the page and gives rows with their places', () async {
      Object? sent;
      messenger.setMockMethodCallHandler(channel, (call) async {
        sent = call.arguments;
        await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(const MethodCall('progress', 40)),
          (_) {},
        );
        return [
          [
            true,
            ['Hello', 95.5, 10, 20, 30, 40],
            ['\u200eworld', 60.0, 40, 20, 60, 40],
          ],
          [
            false,
            [' ', 10.0, 0, 0, 1, 1],
            ['|', 90.0, 0, 0, 1, 1], // the line of a table
          ],
        ];
      });
      final progress = <double>[];
      final page = await PhonePaperReader().read(Uint8List(100 * 200), 100, 200, progress.add);
      expect((sent! as Map)['width'], 100);
      expect(progress, [.4]);
      final row = page.rows.single; // the empty one is gone
      expect([for (final w in row.words) w.text], ['Hello', 'world']);
      expect(row.words.first.box, const Rect.fromLTRB(.1, .1, .3, .2));
      expect(row.words.last.open, true);
    });

    test('the second look at a number wins only if it is a number and sure', () async {
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => [
          [
            true,
            ['السعر', 95.0, 90, 0, 99, 9],
            ['0', 97.0, 70, 0, 80, 9, '7,900', 96.0],
            ['9680', 94.0, 60, 0, 69, 9, '%80', 90.0],
            ['620', 94.0, 50, 0, 59, 9, '0', 40.0],
            ['15', 83.0, 40, 0, 49, 9, 're', 90.0],
            ['60', 93.0, 30, 0, 39, 9, '60Ja445', 80.0], // a part of the Arabic word beside it
            ['\u0661\u0665', 90.0, 30, 0, 39, 9, '10', 90.0], // the second model does not know these digits
          ],
        ],
      );
      final page = await PhonePaperReader().read(Uint8List(100 * 10), 100, 10, (_) {});
      expect(
        [for (final w in page.words) w.text],
        ['السعر', '7,900', '80%', '620', '15', '60', '\u0661\u0665'],
      );
      expect([for (final w in page.words) w.open], [false, true, true, true, true, true, true]);
      expect(page.words.elementAt(1).box, const Rect.fromLTRB(.7, 0, .8, .9));
    });

    group('two columns of text side by side', () {
      /// Rows as Tesseract gives them, on a page of 1000 x 1000.
      List<Object?> row(int y, List<(String, int, int)> words) => [
        true,
        for (final (text, left, right) in words) [text, 95.0, left, y, right, y + 20],
      ];
      List<(String, int, int)> line(String word, int from) => [
        for (var i = 0; i < 5; i++) (word, from + i * 80, from + i * 80 + 70),
      ];
      Future<List<Object?>> asked(List<Object?> rows) async {
        final columns = <Object?>[];
        messenger.setMockMethodCallHandler(channel, (call) async {
          columns.add((call.arguments as Map)['columns']);
          return rows;
        });
        await PhonePaperReader().read(Uint8List(1), 1000, 1000, (_) {});
        return columns;
      }

      test('are read again, one after the other', () async {
        final contract = [
          for (var y = 0; y < 10; y++) row(y * 30, line('المادة', 550) + line('Article', 60)),
        ];
        expect(await asked(contract), [false, true]);
      });

      test('but not one column, and not a table: its rows belong together', () async {
        final text = [
          for (var y = 0; y < 10; y++) row(y * 30, line('word', 60 + y * 7) + line('word', 460 + y * 7)),
        ];
        expect(await asked(text), [false]);
        final table = [
          for (var y = 0; y < 10; y++)
            row(y * 30, [('Crane', 60, 130), ('FL', 140, 200), ('450', 600, 660), ('7,900', 850, 940)]),
        ];
        expect(await asked(table), [false]);
      });
    });

    test('can be stopped', () async {
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return null;
      });
      await PhonePaperReader().stop();
      expect(calls, ['stop']);
    });
  });
}
