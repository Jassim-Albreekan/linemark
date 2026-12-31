import 'dart:ui' as ui;

import 'package:linemark/Pages/chat_screen.dart';
import 'package:linemark/Pages/pages_screen.dart';
import 'package:linemark/Providers/chat_controller.dart';
import 'package:linemark/Providers/message_model.dart';
import 'package:linemark/Providers/source_page.dart';
import 'package:linemark/Widgets/citation_sheet.dart';
import 'package:linemark/Widgets/common.dart';
import 'package:linemark/Widgets/marked_page.dart';
import 'package:linemark/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

const quote = 'The tower crane may lift eight tons at most.';
final pdf = smallPdf(['Safety on the site.', quote, 'Always wear a helmet.'], pages: 3);

void main() {
  late FakeWorld world;
  setUp(() => world = FakeWorld());
  tearDown(() => world.dispose());

  Citation citation({String text = quote, int? page = 1, String name = 'crane.pdf'}) =>
      Citation(number: 2, chunkId: 'd1/0', documentId: 'd1', documentName: name, quote: text, page: page);

  /// Real files and PDFium need real time.
  Future<void> until(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(finder, findsWidgets);
  }

  Finder pages({bool marked = true}) => find.byWidgetPredicate(
    (w) =>
        w is CustomPaint &&
        w.painter is PagePainter &&
        (!marked || (w.painter! as PagePainter).boxes.isNotEmpty),
  );
  PagePainter painter(WidgetTester tester) =>
      tester.widget<CustomPaint>(pages().first).painter! as PagePainter;

  Future<void> open(
    WidgetTester tester,
    Citation c, {
    Future<Uint8List?> Function()? pick,
    Offset? from,
    bool still = false,
  }) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: child!,
        ),
        home: const Scaffold(),
      ),
    );
    openSheet<void>(
      tester.element(find.byType(Scaffold)),
      CitationSheet(
        citation: c,
        from: from,
        loadPassage: world.documents.passage,
        loadPage: () => sourcePage(world.documents, c),
        choose: () async {
          final file = await pick?.call();
          if (file != null) await world.documents.attach(c.documentId, file);
        },
      ),
    ).ignore();
    await tester.pump();
  }

  Future<void> addDocument(WidgetTester tester, {bool file = true, Set<int>? unsure, bool paper = false}) =>
      tester.runAsync(() async {
        await world.addDocument(
          'd1',
          'crane.pdf',
          sentences: ['Safety on the site.', quote],
          pages: 3,
          page: 1,
          open: unsure,
          paper: paper,
        );
        if (file) await world.originals.keep('d1', pdf);
        world.documents.documents;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });

  testWidgets('a source opens on its real page, and the marker runs over the line', (tester) async {
    await addDocument(tester);
    await open(tester, citation(), from: const Offset(40, 700));
    await until(tester, pages());
    final p = painter(tester);
    expect(p.marked.value, 0);
    expect(p.boxes, hasLength(1));
    expect(find.byWidgetPredicate((w) => w is CustomPaint && w.painter is NumberPainter), findsOneWidget);
    await tester.pumpAndSettle();
    expect(p.marked.value, 1);
    // The whole line can be seen, and it is large enough to read.
    final view = tester.getRect(find.byType(LineView));
    final page = tester.getRect(pages());
    final box = p.boxes.single;
    final line = Rect.fromLTRB(
      page.left + box.left * page.width,
      page.top + box.top * page.height,
      page.left + box.right * page.width,
      page.top + box.bottom * page.height,
    );
    expect(view.left <= line.left && view.right >= line.right, true, reason: '$view $line');
    expect(view.top <= line.top && view.bottom >= line.bottom, true, reason: '$view $line');
    expect(line.height, greaterThan(14));
    expect(find.bySemanticsLabel(RegExp(RegExp.escape(quote))), findsOneWidget);
  });

  for (final unsure in [false, true]) {
    testWidgets('the button below the page is not behind the bar of the phone, warning: $unsure', (
      tester,
    ) async {
      tester.view.padding = const FakeViewPadding(bottom: 48);
      tester.view.viewPadding = const FakeViewPadding(bottom: 48);
      await addDocument(tester, unsure: unsure ? {1} : null, paper: true);
      await open(tester, citation(), still: true);
      await until(tester, pages());
      await tester.pumpAndSettle();
      expect(tester.getRect(find.text('Open the whole page')).bottom, lessThanOrEqualTo(915 - 48 - 12));
      expect(find.text('Read from a photo. Check the number.'), unsure ? findsOneWidget : findsNothing);
    });
  }

  testWidgets('with less movement the line is marked at once', (tester) async {
    await addDocument(tester);
    await open(tester, citation(), from: const Offset(40, 700), still: true);
    await until(tester, pages());
    expect(painter(tester).marked.value, 1);
  });

  testWidgets('a tap makes the page full screen, and another page can be turned to', (tester) async {
    await addDocument(tester);
    await open(tester, citation());
    await until(tester, pages());
    await tester.pumpAndSettle();
    final small = tester.getRect(pages());
    await tester.tap(find.byType(LineView));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    // It starts where the page in the sheet was.
    final growing = tester.getRect(find.descendant(of: find.byType(PagesScreen), matching: pages()));
    expect((growing.topLeft - small.topLeft).distance, lessThan(12));
    expect(growing.width, closeTo(small.width, 12));
    await until(tester, find.text('Page 1 of 3'));
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1200);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Page 2 of 3'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is PageThumb && w.current && w.page == 2), findsOneWidget);
    await tester.tap(find.byTooltip('Back to the line'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Page 1 of 3'), findsOneWidget);
    await tester.tap(find.byWidgetPredicate((w) => w is PageThumb && w.page == 3));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Page 3 of 3'), findsOneWidget);
  });

  testWidgets('two fingers zoom without turning the page, and the tab leads back', (tester) async {
    await addDocument(tester);
    await open(tester, citation());
    await until(tester, pages());
    await tester.pumpAndSettle();
    await tester.tap(find.byType(LineView));
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    double width() => tester.getRect(find.descendant(of: find.byType(PageView), matching: pages())).width;
    final before = width();
    final a = await tester.startGesture(const Offset(180, 400), pointer: 1);
    final b = await tester.startGesture(const Offset(230, 400), pointer: 2);
    for (var i = 0; i < 10; i++) {
      await a.moveBy(const Offset(-12, 0));
      await b.moveBy(const Offset(12, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await a.up();
    await b.up();
    await tester.pump(const Duration(milliseconds: 300));
    expect(width(), greaterThan(1.8 * before));
    await tester.drag(find.byType(PageView), const Offset(-200, 0));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Page 1 of 3'), findsOneWidget);
    await tester.tap(find.byTooltip('Back to the line'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(width(), closeTo(before, 1));
  });

  testWidgets('Text shows the passage, which can be selected', (tester) async {
    await addDocument(tester);
    await open(tester, citation());
    await until(tester, pages());
    await tester.pumpAndSettle();
    expect(find.byType(SelectableText), findsNothing);
    await tester.tap(find.text('Text'));
    await tester.pump();
    await until(tester, find.textContaining('Safety on the site.', findRichText: true));
    expect(find.byType(LineView), findsNothing);
    await tester.tap(find.text('Page'));
    await until(tester, pages());
  });

  testWidgets('without the file the text is there, and the file can be chosen', (tester) async {
    await addDocument(tester, file: false);
    Uint8List? next = smallPdf(['Something else']);
    await open(tester, citation(), pick: () async => next);
    await until(tester, find.text('The pages of this file are not on this phone.'));
    await until(tester, find.textContaining(quote, findRichText: true));
    expect(find.text('Text'), findsNothing);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose the file'));
    await until(tester, find.text('This is a different file. Choose the same one.'));
    next = null; // the picker was closed
    await tester.tap(find.text('Choose the file'));
    await tester.pump();
    await until(tester, find.text('Choose the file'));
  });

  testWidgets('the chosen file opens its page', (tester) async {
    late String id;
    await tester.runAsync(() async {
      id = await world.documents.upload('crane.pdf', pdf);
      while (world.documents.ready.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await world.originals.clear();
    });
    final c = Citation(
      number: 1,
      chunkId: '$id/0',
      documentId: id,
      documentName: 'a.pdf',
      quote: quote,
      page: 1,
    );
    await open(tester, c, pick: () async => pdf);
    await until(tester, find.textContaining(quote, findRichText: true));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose the file'));
    await until(tester, pages());
  });

  testWidgets('a scan from another phone has no file to choose', (tester) async {
    await addDocument(tester, file: false, paper: true, unsure: {});
    await open(tester, citation());
    await until(tester, find.text('The photos of this scan are only on the phone that made it.'));
    expect(find.text('Choose the file'), findsNothing);
  });

  testWidgets('a line that is not on the page is never guessed', (tester) async {
    await addDocument(tester);
    await open(tester, citation(text: 'A sentence that nobody wrote.'));
    await until(tester, pages(marked: false));
    await tester.pump(const Duration(seconds: 1));
    expect(pages(), findsNothing);
    expect(find.text('The line could not be found on this page. See Text.'), findsOneWidget);
  });

  testWidgets('an unchecked number is said, on the page and in the text', (tester) async {
    const warning = 'Read from a photo. Check the number.';
    await addDocument(tester, unsure: {1});
    await open(tester, citation());
    await until(tester, pages());
    expect(find.text(warning), findsOneWidget);
    await tester.tap(find.text('Text'));
    await tester.pumpAndSettle();
    expect(find.text(warning), findsOneWidget);
  });

  testWidgets('an unchecked number in another sentence is not', (tester) async {
    await addDocument(tester, unsure: {0});
    await open(tester, citation());
    await until(tester, pages());
    expect(find.text('Read from a photo. Check the number.'), findsNothing);
  });

  testWidgets('a Word file has no pages', (tester) async {
    await addDocument(tester);
    await open(tester, citation(page: null, name: 'crane.docx'));
    await tester.pumpAndSettle();
    expect(find.textContaining(quote, findRichText: true), findsOneWidget);
    expect((find.text('Text').evaluate().length, find.text('Choose the file').evaluate().length), (0, 0));
  });

  testWidgets('from the chat to the page', (tester) async {
    await addDocument(tester);
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ChatController chat = world.controller();
    addTearDown(chat.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: ChatScreen(
          chat: chat,
          documents: world.documents,
          voice: FakeVoice(),
          openLink: (_) async => true,
          onSignOut: () {},
          onDeleteAccount: () {},
        ),
      ),
    );
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'What may the tower crane lift at most?');
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    await until(tester, find.text('p. 1'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('p. 1'));
    await tester.pump();
    await until(tester, pages());
    SystemChannels.platform; // the page is there without any error
  });

  test('the marker does not hide the print, and the page is not white', () async {
    final recorder = ui.PictureRecorder();
    final white = ui.PictureRecorder();
    Canvas(white)
      ..drawColor(Colors.white, BlendMode.src)
      ..drawRect(const Rect.fromLTWH(40, 40, 10, 10), Paint()..color = Colors.black);
    PagePainter(
      image: await white.endRecording().toImage(100, 100),
      boxes: const [Rect.fromLTRB(.2, .3, .8, .6)],
      marked: const AlwaysStoppedAnimation(1),
      fromRight: false,
    ).paint(Canvas(recorder), const Size(100, 100));
    final image = await recorder.endRecording().toImage(100, 100);
    final bytes = (await image.toByteData())!;
    int at(int x, int y) => bytes.getUint32((y * 100 + x) * 4);
    expect(at(5, 5), 0xebf2edff);
    expect(at(45, 45), 0x000000ff);
    final yellow = at(30, 45);
    expect(yellow >> 24, greaterThan(220));
    expect((yellow >> 8) & 0xff, lessThan(90));
  });

  test('the page is placed so that the line is in the middle, but never leaves a gap', () {
    const view = Size(364, 300), page = Size(500, 700);
    final middle = pageAround(const [Rect.fromLTRB(.2, .5, .6, .52)], page, view);
    expect(middle.width, greaterThan(view.width));
    expect(middle.top + .51 * middle.height, closeTo(150, 1));
    final top = pageAround(const [Rect.fromLTRB(.05, .01, .3, .03)], page, view);
    expect((top.left, top.top), (0, 0));
    final wide = pageAround(const [Rect.fromLTRB(.02, .5, .98, .52)], page, view);
    expect(wide.width * .96, lessThanOrEqualTo(view.width));
    final none = pageAround(const [], page, view);
    expect((none.width, none.top), (view.width, 0));
    // A quote over many rows starts at the top.
    final long = pageAround(
      [for (var i = 0; i < 20; i++) Rect.fromLTRB(.1, .1 + .04 * i, .9, .13 + .04 * i)],
      page,
      view,
    );
    expect(long.top + .1 * long.height, inInclusiveRange(0, 40));
  });
}
