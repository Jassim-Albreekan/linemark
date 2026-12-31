import 'dart:async';
import 'dart:io';

import 'package:linemark/Pages/documents_screen.dart';
import 'package:linemark/Pages/home_page.dart';
import 'package:linemark/Pages/scan_screen.dart';
import 'package:linemark/Providers/api_exception.dart';
import 'package:linemark/Providers/documents.dart';
import 'package:linemark/Providers/message_model.dart';
import 'package:linemark/Providers/originals.dart';
import 'package:linemark/Providers/paper_reader.dart';
import 'package:linemark/Providers/source_page.dart';
import 'package:linemark/Widgets/document_picker_sheet.dart';
import 'package:linemark/Widgets/marked_page.dart';
import 'package:linemark/Widgets/reading_page.dart';
import 'package:linemark/rag/pages.dart';
import 'package:linemark/rag/read_file.dart';
import 'package:linemark/rag/split.dart';
import 'package:linemark/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

final scanned = File('test/files/scanned.pdf').readAsBytesSync();
final empty = smallPdf([], pages: 3); // three pages without any text

void main() {
  late FakeWorld world;
  setUp(() => world = FakeWorld());
  tearDown(() => world.dispose());

  /// Real files and PDFium need real time.
  Future<void> wait(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 150 && !done(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(done(), true);
  }

  Future<void> until(WidgetTester tester, Finder finder) => wait(tester, () => finder.evaluate().isNotEmpty);

  void phone(WidgetTester tester, [Size size = const Size(412, 915)]) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  late Map<int, ReadPage>? added;
  late String? addedName;
  late Object? result;

  Future<void> open(
    WidgetTester tester,
    FakeReader reader, {
    Uint8List? pdf,
    List<int>? pages,
    String? name,
    Exception? refused,
    Size size = const Size(412, 915),
    TextDirection side = TextDirection.ltr,
  }) async {
    phone(tester, size);
    added = null;
    addedName = null;
    result = 'open';
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        builder: (_, child) => Directionality(textDirection: side, child: child!),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await Navigator.of(context).push(
              MaterialPageRoute<String>(
                builder: (_) => ScanScreen(
                  name: name,
                  pdf: pdf ?? smallPdf(['x']),
                  pages: pages,
                  reader: reader,
                  onAdd: (name, read) async {
                    if (refused != null) throw refused;
                    addedName = name;
                    added = read;
                    return 'new-id';
                  },
                ),
              ),
            ),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pump();
  }

  Finder rowWith(String text) =>
      find.byWidgetPredicate((w) => w is Text && (w.textSpan?.toPlainText().contains(text) ?? false));
  List<Rect> marked(WidgetTester tester) => tester
      .widgetList<CustomPaint>(find.byWidgetPredicate((w) => w is CustomPaint && w.painter is PagePainter))
      .expand((w) => (w.painter! as PagePainter).boxes)
      .toList();
  String field(WidgetTester tester) => tester.widget<TextField>(find.byType(TextField).last).controller!.text;

  group('reading', () {
    testWidgets('the line stands where the reader really is', (tester) async {
      final reader = FakeReader([
        readPage(['Hello world']),
      ])..hold = Completer();
      await open(tester, reader);
      await wait(tester, () => reader.progress != null);
      expect(find.text('Reading page 1 of 1'), findsOneWidget);
      double line() =>
          (tester
                      .widget<CustomPaint>(
                        find.byWidgetPredicate((w) => w is CustomPaint && w.painter is ReadingLine),
                      )
                      .painter!
                  as ReadingLine)
              .at;
      expect(line(), 0);
      reader.progress!(.6);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(line(), closeTo(.6, .001));
      reader.hold!.complete();
      await until(tester, find.text('Check the text'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('leaving stops the reader', (tester) async {
      final reader = FakeReader([
        readPage(['Hello']),
      ])..hold = Completer();
      await open(tester, reader, name: 'file.pdf');
      await wait(tester, () => reader.progress != null);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(result, null);
      expect(reader.stopped, 1);
      reader.hold!.complete();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a problem can be tried again, and read pages are kept', (tester) async {
      final reader = FakeReader([
        readPage(['First page']),
        readPage(['Second page']),
      ]);
      await open(tester, reader, pdf: empty, pages: [1, 3]);
      await wait(tester, () => reader.asked == 1);
      reader.failure = StateError('also an Error, not only an Exception');
      await until(tester, find.text('The pages could not be read. Try again.'));
      await tester.tap(find.text('Try again').last);
      await until(tester, find.text('Check the text'));
      expect(reader.asked, 2);
      await tester.tap(find.text('Add to documents'));
      await tester.pumpAndSettle();
      expect(added!.keys, [1, 3]);
    });

    testWidgets('a start that failed can fail again without waiting for ever', (tester) async {
      await open(tester, FakeReader([]), pdf: Uint8List.fromList([1, 2, 3]));
      await until(tester, find.text('The pages could not be read. Try again.'));
      await tester.tap(find.text('Try again').last);
      await tester.pump();
      await until(tester, find.text('The pages could not be read. Try again.'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('pages without text say so', (tester) async {
      await open(tester, FakeReader([ReadPage([])]));
      await until(tester, find.text('No text was found on the pages.'));
      expect(find.text('Add to documents'), findsNothing);
    });
  });

  group('checking', () {
    testWidgets('numbers on a page without a word are checked too, if the document is Arabic', (
      tester,
    ) async {
      await open(
        tester,
        FakeReader([
          readPage(['السعر اليومي']),
          readPage(['450 380']),
        ]),
        pdf: empty,
        pages: [1, 2],
      );
      await until(tester, find.text('Check the text'));
      expect(find.text('2 places to check'), findsOneWidget);
    });

    testWidgets('every number of an Arabic page is a place to check', (tester) async {
      await open(
        tester,
        FakeReader([
          readPage(['يحصل الموظف على 21 يومًا', 'بعد 5 سنوات'], fromRight: true),
        ]),
      );
      await until(tester, find.text('2 places to check'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start checking'));
      await tester.pumpAndSettle();
      expect(field(tester), '21');
      expect(marked(tester).single.left, closeTo(.8 - 3 * .11, .001), reason: 'the photo shows it');
      await tester.tap(find.text('Right'));
      await tester.pumpAndSettle();
      expect(find.text('1 place to check'), findsOneWidget);
      expect(field(tester), '5');
      await tester.tap(find.text('Right'));
      await tester.pumpAndSettle();
      expect(find.text('Everything is checked'), findsOneWidget);
      await tester.tap(find.text('Add to documents'));
      await tester.pumpAndSettle();
      expect(result, 'new-id');
      expect(added![1]!.openCount, 0);
    });

    testWidgets('a corrected word is saved and keeps its place', (tester) async {
      await open(
        tester,
        FakeReader([
          readPage(['The crane lifts 8O? tons']),
        ]),
      );
      await until(tester, find.text('1 place to check'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start checking'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '80');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(rowWith('The crane lifts 80 tons'), findsOneWidget);
      await tester.tap(find.text('Add to documents'));
      await tester.pumpAndSettle();
      final row = added![1]!.printed.single;
      expect(row.text, 'The crane lifts 80 tons');
      expect(row.words[3].left, closeTo(.1 + 3 * .11, .001));
    });

    testWidgets('any word can be corrected, from the text and from the photo', (tester) async {
      await open(
        tester,
        FakeReader([
          readPage(['Hello wonderful world', 'Second row here']),
        ]),
      );
      await until(tester, find.text('Everything is checked'));
      await tester.pumpAndSettle();
      final row = tester.getRect(rowWith('Hello wonderful world'));
      await tester.tapAt(row.centerLeft + const Offset(100, 0));
      await tester.pumpAndSettle();
      expect(field(tester), 'wonderful');
      await tester.tap(find.text('Later'));
      await tester.pumpAndSettle();
      expect(find.text('Add to documents'), findsOneWidget);
      // The whole page is seen again. "Second" stands at 10 to 20 percent of its width, 20 percent down.
      final photo = tester.getRect(
        find.byWidgetPredicate((w) => w is CustomPaint && w.painter is PagePainter),
      );
      await tester.tapAt(photo.topLeft + Offset(photo.width * .15, photo.height * .21));
      await tester.pumpAndSettle();
      expect(field(tester), 'Second');
      expect(marked(tester).single.top, closeTo(.2, .001));
    });

    testWidgets('the next place can be on another page', (tester) async {
      await open(
        tester,
        FakeReader([
          readPage(['Fine words', 'and 2O? more']),
          readPage(['On page thr3e?']),
        ]),
        pdf: empty,
        pages: [1, 2],
      );
      await until(tester, find.text('2 places to check'));
      await tester.pumpAndSettle();
      expect(find.text('Page 1 of 2'), findsOneWidget);
      await tester.tap(find.text('Start checking'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Right'));
      await until(tester, find.text('Page 2 of 2'));
      await tester.pumpAndSettle();
      expect(field(tester), 'thr3e');
      await tester.tap(find.byTooltip('Previous page'));
      await until(tester, find.text('Page 1 of 2'));
    });

    testWidgets('adding with open places asks once', (tester) async {
      await open(
        tester,
        FakeReader([
          readPage(['About 8O? tons']),
        ]),
      );
      await until(tester, find.text('1 place to check'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to documents'));
      await tester.pumpAndSettle();
      expect(find.textContaining('1 place is not checked.'), findsOneWidget);
      await tester.tap(find.text('Keep checking'));
      await tester.pumpAndSettle();
      expect(added, null);
      await tester.tap(find.text('Add to documents'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add anyway'));
      await tester.pumpAndSettle();
      expect(added![1]!.openCount, 1);
      expect(result, 'new-id');
    });

    testWidgets('back closes the word first, then asks before the work is lost', (tester) async {
      await open(
        tester,
        FakeReader([
          readPage(['About 8O? tons']),
        ]),
      );
      await until(tester, find.text('1 place to check'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start checking'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Right'), findsNothing);
      expect(find.text('Stop without saving?'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Stop without saving?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(result, 'open');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stop'));
      await tester.pumpAndSettle();
      expect((result, added), (null, null));
    });

    testWidgets('a scan gets the name of its first line, and it can be changed', (tester) async {
      await open(
        tester,
        FakeReader([
          readPage(['-- 7', 'Lease contract', 'Some text.']),
        ]),
      );
      await until(tester, find.text('Everything is checked'));
      await tester.pumpAndSettle();
      expect(field(tester), 'Lease contract');
      await tester.enterText(find.byType(TextField), '  ');
      await tester.tap(find.text('Add to documents'));
      await tester.pumpAndSettle();
      expect(addedName, startsWith('Scan 20'), reason: 'never without a name');
    });

    testWidgets('a refused document keeps the work', (tester) async {
      await open(
        tester,
        FakeReader([
          readPage(['Some text']),
        ]),
        refused: const ApiException('too_many_documents', 'You have 50 documents. Delete one first.'),
      );
      await until(tester, find.text('Everything is checked'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to documents'));
      await tester.pumpAndSettle();
      expect(find.text('You have 50 documents. Delete one first.'), findsOneWidget);
      expect(rowWith('Some text'), findsWidgets);
      expect(result, 'open');
    });

    testWidgets('a page that looks like an Arabic table gets a warning', (tester) async {
      await open(
        tester,
        FakeReader([
          readPage([for (var i = 1; i < 6; i++) 'رافعة ${i}00 ${i}50'], gap: .12, fromRight: true),
        ]),
      );
      await until(tester, find.textContaining('looks like a table'));
    });

    for (final size in const [Size(320, 480), Size(740, 360), Size(1000, 700)]) {
      testWidgets('fits on $size, with large text and the keyboard', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await open(
          tester,
          FakeReader([
            readPage(['يحصل الموظف على 21 يومًا'], fromRight: true),
          ]),
          size: size,
          side: TextDirection.rtl,
        );
        await until(tester, find.text('1 place to check'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Start checking'));
        await tester.pumpAndSettle();
        tester.view.viewInsets = FakeViewPadding(bottom: size.height * .5);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('files with pictures', () {
    test('a file with only pictures tells which pages', () {
      expect(
        () => textOf(scanned),
        throwsA(isA<BadFile>().having((e) => (e.code, e.pages.first), 'pages', ('scanned', 1))),
      );
      expect(() => textOf(empty), throwsA(isA<BadFile>().having((e) => e.pages, 'pages', [1, 2, 3])));
    });

    test('more than 20 are refused', () {
      expect(
        () => textOf(smallPdf([], pages: 21)),
        throwsA(isA<BadFile>().having((e) => e.code, 'code', 'too_many_pictures')),
      );
    });

    test('read pages and printed pages keep their order', () {
      final mixed = smallPdf(['The first page is printed.'], pages: 2);
      final text = textOf(
        mixed,
        read: {
          2: [
            Block('The second was read.', page: 2, open: {1}),
          ],
        },
      );
      final passage = split(text.blocks).single;
      expect(passage.sentences, ['The first page is printed.', 'The second was read.']);
      expect(passage.pages, [1, 2]);
      expect(passage.open, {1});
    });

    test('nothing was found on them', () {
      expect(
        () => textOf(empty, read: {1: [], 2: [], 3: []}),
        throwsA(isA<BadFile>().having((e) => e.code, 'code', 'empty_file')),
      );
    });
  });

  group('documents', () {
    Future<void> ready(String id) async {
      for (var i = 0; i < 100 && !world.documents.ready.any((d) => d.id == id); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(world.documents.ready.map((d) => d.id), contains(id));
    }

    test('a scan is saved with its open places, and its photos only here', () async {
      await world.documents.refresh();
      final page = readPage(['The crane lifts 8O? tons.', 'Wear a helmet.']);
      final id = await world.documents.upload('Crane', scanned, read: {1: page}, paper: true);
      await ready(id);
      final passage = await world.documents.passageOf('$id/0');
      expect(passage.sentences, ['The crane lifts 8O tons.', 'Wear a helmet.']);
      expect(passage.open, {0});
      expect(passage.paper, true);
      expect(await world.originals.path(id), isNotNull);
      expect(await world.originals.read(id, 1), hasLength(2));
      expect(await world.originals.scans(), 1);
      // Another phone reads the same from Firestore.
      final other = DocumentsController(
        db: world.db,
        uid: 'u1',
        ai: world.phone,
        originals: Originals(Future.value(Directory.systemTemp.createTempSync('other'))),
      );
      addTearDown(other.dispose);
      final there = await other.passageOf('$id/0');
      expect(there.open, {0});
      expect(there.paper, true);
      expect(await other.originals.scans(), 0);
      final saved = (await world.db.doc('users/u1/documents/$id').get()).data()!;
      expect(
        saved.keys,
        unorderedEquals(['fileName', 'pageCount', 'passageCount', 'parts', 'embedder', 'createdAt']),
        reason: 'the live rules allow nothing else',
      );
      await world.documents.delete(id);
      expect(await world.originals.scans(), 0);
    });

    test('a PDF with read pages is not a scan: its file can be chosen again', () async {
      await world.documents.refresh();
      final id = await world.documents.upload(
        'a.pdf',
        scanned,
        read: {
          1: readPage(['Some text here.']),
        },
      );
      await ready(id);
      expect((await world.documents.passageOf('$id/0')).paper, false);
      expect(await world.originals.scans(), 0);
      expect(await world.originals.read(id, 1), hasLength(1));
    });

    test('a scan that could not be processed is not lost', () async {
      await world.documents.refresh();
      world.phone.failWith = Exception('no memory');
      final id = await world.documents.upload(
        'Crane',
        scanned,
        read: {
          1: readPage(['Some text here.']),
        },
        paper: true,
      );
      for (var i = 0; i < 100 && world.documents.isWorking; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(world.documents.documents!.single.status, 'failed');
      expect(await world.originals.path(id), isNotNull);
      world.documents.again(id);
      await ready(id);
      expect((await world.documents.passageOf('$id/0')).paper, true);
    });

    test('closing the app in the middle loses no scan and no correction', () async {
      await world.documents.refresh();
      world.phone.failWith = Exception('closed');
      final id = await world.documents.upload(
        'Crane',
        scanned,
        read: {
          1: readPage(['It lifts 8? tons.']),
        },
        paper: true,
      );
      for (var i = 0; i < 100 && world.documents.isWorking; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      // The next start has only what is on the phone.
      DocumentsController start() =>
          DocumentsController(db: world.db, uid: 'u1', ai: world.phone, originals: world.originals);
      final next = start();
      addTearDown(next.dispose);
      for (var i = 0; i < 100 && next.ready.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(next.ready.single.fileName, 'Crane');
      final passage = await next.passageOf('$id/0');
      expect((passage.sentences.single, passage.paper), ('It lifts 8 tons.', true));
      expect(passage.open, {0});
      expect(await world.originals.path(id), isNotNull);
      expect(await world.originals.read(id, 1), hasLength(1));
      // And only once.
      final third = start();
      addTearDown(third.dispose);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(third.documents, hasLength(1));
      expect(third.isWorking, false);
      expect(await world.originals.path(id), isNotNull);
    });

    test('a line that stands twice in a passage gets no marker, rather than a wrong one', () async {
      const price = 'Price 7 dollars.';
      final id = 'a' * 32;
      await world.addDocument(
        id,
        'plans.pdf',
        sentences: ['Basic plan.', price, 'Pro plan.', price],
        page: 1,
        open: {3},
      );
      Printed row(String text, double y) => (
        text: text,
        words: [for (final (i, _) in text.split(' ').indexed) Rect.fromLTWH(.1 * i, y, .09, .05)],
      );
      await world.originals.keep(
        id,
        scanned,
        read: {
          1: [row('Basic plan.', .1), row(price, .2), row('Pro plan.', .3), row(price, .4)],
        },
      );
      Future<SourcePage> source(String quote) => sourcePage(
        world.documents,
        Citation(
          number: 1,
          chunkId: '$id/0',
          documentId: id,
          documentName: 'plans.pdf',
          quote: quote,
          page: 1,
        ),
      );
      final twice = await source(price);
      expect(twice.boxes, isNull);
      expect(twice.unsure, true, reason: 'one of the two was not checked');
      expect((await source('Pro plan.')).boxes!.single.top, closeTo(.3, .001));
    });

    test('the size limit is for files, not for scans', () async {
      final large = Uint8List(DocumentsController.maxBytes + 1)..setAll(0, scanned);
      await expectLater(world.documents.upload('a.pdf', large), throwsA(isA<ApiException>()));
      await expectLater(
        world.documents.upload('a.pdf', scanned),
        throwsA(isA<PicturePages>().having((e) => e.pages.first, 'page', 1)),
      );
    });
  });

  group('the way there', () {
    final reader = FakeReader([]);

    Future<void> show(WidgetTester tester, Widget child) async {
      phone(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(body: child),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('without a scanner there is no button', (tester) async {
      await show(tester, DocumentsScreen(controller: world.documents));
      expect(find.text('Scan paper'), findsNothing);
      await show(tester, DocumentPickerSheet(documents: world.documents, selected: const []));
      expect(find.text('Scan paper'), findsNothing);
    });

    testWidgets('a scan ends in the list, and a chat with chosen documents gets it', (tester) async {
      await world.addDocument('d1', 'HR policy.pdf');
      final reader = FakeReader([
        readPage(['Lease contract']),
      ]);
      await show(
        tester,
        DocumentPickerSheet(
          documents: world.documents,
          selected: const ['d1'],
          reader: reader,
          scan: () async => scanned,
        ),
      );
      await tester.tap(find.text('Scan paper'));
      await tester.pump();
      await until(tester, find.text('Everything is checked'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to documents'));
      final row = find.widgetWithText(CheckboxListTile, 'Lease contract');
      await until(tester, row);
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(row).value, true);
    });

    testWidgets('closing the scanner does nothing', (tester) async {
      await show(
        tester,
        DocumentsScreen(controller: world.documents, reader: reader, scan: () async => null),
      );
      await tester.tap(find.text('Scan paper'));
      await tester.pumpAndSettle();
      expect(find.byType(ScanScreen), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('the scanner needs the internet once', (tester) async {
      await show(
        tester,
        DocumentsScreen(
          controller: world.documents,
          reader: reader,
          scan: () =>
              scanWithGoogle(() async => throw PlatformException(code: 'x', message: 'Failed to start')),
        ),
      );
      await tester.tap(find.text('Scan paper'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Connect to the internet once'), findsOneWidget);
    });

    test('a cancelled scan is not an error', () async {
      expect(
        await scanWithGoogle(() async => throw PlatformException(code: 'x', message: 'Operation cancelled')),
        null,
      );
    });

    test('the copy of the scanner is deleted after reading it', () async {
      final file = File('${Directory.systemTemp.createTempSync().path}/scan.pdf')..writeAsBytesSync([1, 2]);
      expect(await scanWithGoogle(() async => file.path), [1, 2]);
      expect(file.existsSync(), false);
    });

    testWidgets('without the AI nobody takes photos for nothing', (tester) async {
      world.phone.installed.clear();
      var taken = 0;
      await show(
        tester,
        DocumentsScreen(
          controller: world.documents,
          reader: reader,
          scan: () async {
            taken++;
            return null;
          },
        ),
      );
      await tester.tap(find.text('Scan paper'));
      await tester.pumpAndSettle();
      expect(taken, 0);
      expect(find.text('Download the AI for documents first.'), findsOneWidget);
    });

    testWidgets('a PDF with pictures asks, then reads them', (tester) async {
      final reader = FakeReader([
        readPage(['Read from a picture.']),
      ]);
      await show(
        tester,
        DocumentsScreen(
          controller: world.documents,
          reader: reader,
          pick: () async => (name: 'old.pdf', bytes: scanned),
        ),
      );
      await tester.tap(find.text('Add a document'));
      await until(tester, find.textContaining('only pictures of text. Read them now?'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Read them'));
      await tester.pump();
      await until(tester, find.text('Everything is checked'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing, reason: 'the file has a name');
      await tester.tap(find.text('Add to documents'));
      await until(tester, find.text('old.pdf'));
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group('signing out', () {
    Future<bool?> ask(WidgetTester tester, int scans, String? tap) async {
      bool? answer;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => answer = await mayLoseScans(context, scans),
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      if (tap != null) {
        expect(find.textContaining('The photos of $scans scans are only on this phone'), findsOneWidget);
        await tester.tap(find.text(tap));
        await tester.pumpAndSettle();
      }
      return answer;
    }

    testWidgets('asks when a document is not finished', (tester) async {
      bool? answer;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => answer = await mayLoseScans(context, 1, unfinished: 2),
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      expect(find.textContaining('The photos of 1 scan are only on this phone'), findsOneWidget);
      expect(find.textContaining('2 documents are not finished and will be lost.'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(answer, false);
    });

    testWidgets('asks when photos would be lost', (tester) async {
      expect(await ask(tester, 0, null), true);
      expect(await ask(tester, 2, 'Cancel'), false);
      expect(await ask(tester, 2, 'Sign out'), true);
    });
  });
}
