import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:linemark/Pages/share_screen.dart';
import 'package:linemark/Providers/message_model.dart';
import 'package:linemark/Providers/originals.dart';
import 'package:linemark/Providers/source_page.dart';
import 'package:linemark/Widgets/clipping.dart';
import 'package:linemark/Widgets/glyphs.dart';
import 'package:linemark/Widgets/marked_page.dart';
import 'package:linemark/Widgets/message_bubble.dart';
import 'package:linemark/rag/pages.dart';
import 'package:linemark/rag/picture_pdf.dart';
import 'package:linemark/theme.dart';
import 'package:linemark/words.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

const quote = 'The tower crane may lift eight tons at most.';

Citation citation(int number, {String text = quote, String name = 'crane.pdf', int? page = 1, String? url}) =>
    Citation(
      number: number,
      chunkId: 'd1/0',
      documentId: 'd1',
      documentName: name,
      quote: text,
      page: page,
      url: url == null ? null : Uri.parse(url),
    );

Message answer(String text, {List<Citation> citations = const [], String status = 'complete'}) =>
    Message(messageId: 'a1', message: text, isSentByMe: false, status: status, citations: citations);

void main() {
  late Directory folder;
  late SourcePage crane;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('share_test');
    final file = File('${folder.path}/crane.pdf')
      ..writeAsBytesSync(smallPdf(['Safety on the site.', quote, 'Always wear a helmet.']));
    crane = SourcePage(
      path: file.path,
      sizes: const [Size(500, 700)],
      boxes: const [Rect.fromLTWH(.08, .17, .8, .03)],
    );
  });
  tearDown(() => folder.deleteSync(recursive: true));

  Future<void> until(WidgetTester tester, bool Function() there) async {
    for (var i = 0; i < 200 && !there(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(there(), true);
  }

  final sent = <({String? text, String? type, Uint8List? bytes})>[];
  setUp(sent.clear);

  Future<void> open(
    WidgetTester tester,
    Message message, {
    String question = 'How much can the crane lift?',
    SourcePage? page,
    Size size = const Size(412, 915),
    double textSize = 1,
    Locale locale = const Locale('en'),
    Object? failure,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        supportedLocales: L10n.supportedLocales,
        localizationsDelegates: L10n.localizationsDelegates,
        theme: buildTheme(Brightness.dark),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textSize)),
          child: child!,
        ),
        home: ShareScreen(
          question: question,
          answer: message,
          loadPage: (_) async => page ?? const SourcePage(),
          from: const Rect.fromLTWH(20, 500, 370, 120),
          send: (params) async {
            if (failure != null) throw failure;
            final file = params.files?.single;
            // The bytes, because the file is gone afterwards.
            sent.add((
              text: params.text,
              type: file?.mimeType,
              bytes: file == null ? null : File(file.path).readAsBytesSync(),
            ));
          },
        ),
      ),
    );
    await until(tester, () {
      final button = find.widgetWithText(OutlinedButton, 'PDF');
      return button.evaluate().isNotEmpty && tester.widget<OutlinedButton>(button).enabled;
    });
    await tester.pumpAndSettle();
  }

  Finder inClipping(Finder what) => find.descendant(of: find.byType(Clipping), matching: what);
  Finder text(String part) => inClipping(find.textContaining(part, findRichText: true));

  group('the icon', () {
    Future<void> show(WidgetTester tester, Message message, {void Function(Rect)? onShare}) =>
        tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(),
            home: Scaffold(
              body: MessageBubble(message: message, onShare: onShare ?? (_) {}),
            ),
          ),
        );

    testWidgets('stands below a finished answer, and says where the answer is', (tester) async {
      Rect? from;
      await show(tester, answer('Eight tons.'), onShare: (rect) => from = rect);
      await tester.tap(find.byTooltip('Share'));
      expect(from!.contains(tester.getCenter(find.textContaining('Eight tons.', findRichText: true))), true);
    });

    testWidgets('is not there for a question or an answer without an end', (tester) async {
      for (final message in [
        const Message(messageId: 'q', message: 'Why?', isSentByMe: true),
        answer('Eight', status: 'streaming'),
        answer('Eight', status: 'stopped'),
        answer('Eight', status: 'error'),
        answer(''),
      ]) {
        await show(tester, message);
        expect(icon(Glyph.share), findsNothing, reason: '${message.status} "${message.message}"');
      }
    });
  });

  group('the clipping', () {
    testWidgets('has the question, the answer and the real line with its marker', (tester) async {
      await open(tester, answer('Eight tons at most [2].', citations: [citation(2)]), page: crane);
      expect(text('How much can the crane lift?'), findsOneWidget);
      expect(text('Eight tons at most [2].'), findsOneWidget);
      expect(text('crane.pdf'), findsOneWidget);
      expect(text('Page 1'), findsOneWidget);
      expect(text('Linemark'), findsOneWidget);
      final page = tester.widget<CustomPaint>(
        inClipping(find.byWidgetPredicate((w) => w is CustomPaint && w.painter is PagePainter)),
      );
      expect((page.painter! as PagePainter).boxes, crane.boxes);
      expect(text(quote), findsNothing, reason: 'it can be read on the page');
    });

    testWidgets('has the quote if the page is not on this phone, or the line was not found', (tester) async {
      await open(tester, answer('Eight [1].', citations: [citation(1)]));
      expect(text(quote), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await open(
        tester,
        answer('Eight [1].', citations: [citation(1)]),
        page: SourcePage(path: crane.path, sizes: crane.sizes),
      );
      expect(text(quote), findsOneWidget);
    });

    testWidgets('shows three sources and counts the others', (tester) async {
      await open(
        tester,
        answer(
          'Many.',
          citations: [for (var i = 1; i <= 5; i++) citation(i, name: 'file$i.txt', page: null)],
        ),
      );
      for (var i = 1; i <= 5; i++) {
        expect(text('file$i.txt'), i <= 3 ? findsOneWidget : findsNothing);
      }
      expect(text('and 2 more sources'), findsOneWidget);
    });

    testWidgets('shows the site and the address of a web page', (tester) async {
      final web = citation(1, name: 'Tower cranes', page: null, url: 'https://cranes.example/safety');
      await open(tester, answer('Eight [1].', citations: [web]));
      expect(text('cranes.example'), findsWidgets);
      expect(text('Tower cranes'), findsOneWidget);
      expect(text('https://cranes.example/safety'), findsOneWidget);
    });

    testWidgets('says when a number from a photo was not checked', (tester) async {
      await open(
        tester,
        answer('Eight [1].', citations: [citation(1)]),
        page: const SourcePage(unsure: true),
      );
      expect(text(english.readFromPhoto), findsOneWidget);
      await tester.tap(find.text('Text'));
      await tester.pumpAndSettle();
      expect(sent.single.text, contains(english.readFromPhoto));
    });

    testWidgets('follows the language of the answer, not of the app', (tester) async {
      await open(
        tester,
        answer('ثمانية أطنان [1].', citations: [citation(1, text: 'ترفع الرافعة ثمانية أطنان.')]),
        question: 'كم ترفع الرافعة؟',
      );
      expect(Directionality.of(tester.element(text('ثمانية أطنان [1].'))), TextDirection.rtl);
      expect(text(arabic.page(1)), findsOneWidget);
      expect(find.text('Picture'), findsOneWidget, reason: 'the buttons speak the language of the app');
    });

    for (final size in const [Size(320, 480), Size(740, 360), Size(1000, 700)]) {
      testWidgets('fits on $size with large text', (tester) async {
        await open(
          tester,
          answer('Eight tons at most [2]. ' * 6, citations: [citation(2)]),
          page: crane,
          size: size,
          textSize: 2,
        );
        expect(tester.takeException(), null);
        for (final name in ['Picture', 'PDF', 'Text']) {
          await tester.ensureVisible(find.text(name));
          expect(find.text(name).hitTestable(), findsOneWidget);
        }
      });
    }
  });

  group('what is sent', () {
    testWidgets('a picture of the clipping', (tester) async {
      await open(tester, answer('Eight tons at most [2].', citations: [citation(2)]), page: crane);
      final shown = tester.getSize(find.byType(Clipping));
      await tester.tap(find.text('Picture'));
      await until(tester, () => sent.isNotEmpty);
      expect(sent.single.type, 'image/png');
      final picture = (await tester.runAsync(() async {
        final codec = await ui.instantiateImageCodec(sent.single.bytes!);
        return (await codec.getNextFrame()).image;
      }))!;
      expect(picture.width, (clippingWidth + 2 * 20) * 3);
      expect(picture.height, closeTo((shown.height + 2 * 20) * 3, 3));
      final pixels = (await tester.runAsync(picture.toByteData))!.buffer.asUint8List();
      var marked = 0, clear = 0;
      for (var i = 0; i < pixels.length; i += 4) {
        if (pixels[i + 3] != 255) clear++;
        if (pixels[i] > 200 && pixels[i + 1] > 180 && pixels[i + 2] < 110) marked++;
      }
      expect(clear, 0, reason: 'some apps show clear pixels as black');
      expect(marked, greaterThan(5000), reason: 'the marker is on it');
      picture.dispose();
    });

    testWidgets('a PDF with as many pages as it needs', (tester) async {
      await open(tester, answer('Eight tons at most. ' * 200));
      await tester.tap(find.text('PDF'));
      await until(tester, () => sent.isNotEmpty);
      expect(sent.single.type, 'application/pdf');
      final file = File('${folder.path}/shared.pdf')..writeAsBytesSync(sent.single.bytes!);
      final sizes = (await tester.runAsync(() => onPdf(() => pageSizes(file.path))))!;
      expect(sizes.length, greaterThan(1));
      expect(sizes.toSet(), {const Size(595, 842)});
      final last = (await tester.runAsync(() => onPdf(() => drawPage(file.path, sizes.length, 300))))!;
      expect(last.pixels.where((p) => p < 80), isNotEmpty, reason: 'the last page has text');
    });

    testWidgets('a text with every source', (tester) async {
      await open(
        tester,
        answer(
          'Eight [1], or nine [4].',
          citations: [
            citation(1),
            citation(2),
            citation(3),
            citation(4, name: 'Cranes', page: null, url: 'https://cranes.example/a'),
          ],
        ),
      );
      await tester.tap(find.text('Text'));
      await tester.pumpAndSettle();
      final words = sent.single.text!;
      expect(words, startsWith('How much can the crane lift?\n\nEight [1], or nine [4].'));
      expect(words, contains('[1] crane.pdf, Page 1\n“$quote”'));
      expect(words, contains('[4] Cranes\nhttps://cranes.example/a'));
    });

    testWidgets('a very long answer is no picture', (tester) async {
      await open(tester, answer('Eight tons at most. ' * 500));
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Picture')).enabled, false);
      expect(find.text(english.tooLongForPicture), findsOneWidget);
      expect(tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'PDF')).enabled, true);
    });

    testWidgets('a problem is told, and it can be tried again', (tester) async {
      await open(tester, answer('Eight.'), failure: PlatformExceptionLike());
      await tester.tap(find.text('Picture'));
      await until(tester, () => find.text(english.didNotWork).evaluate().isNotEmpty);
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Picture')).enabled, true);
    });

    testWidgets('no file stays behind', (tester) async {
      Set<String> left() => {
        for (final file in Directory.systemTemp.listSync())
          if (file.path.contains('linemark_share')) file.path,
      };
      final before = left();
      await open(tester, answer('Eight.'));
      await tester.tap(find.text('Picture'));
      await until(tester, () => sent.isNotEmpty);
      await tester.pumpAndSettle();
      await until(tester, () => left().difference(before).isEmpty);
    });
  });

  test('what a killed app or the share window left behind goes away at the next start', () async {
    final scan = Directory('${folder.path}/linemark_scanX')..createSync();
    File('${scan.path}/scan.pdf').createSync();
    final shared = Directory('${folder.path}/share_plus')..createSync();
    final picked = Directory('${folder.path}/file_picker')..createSync();
    final other = File('${folder.path}/other')..createSync();
    await clearTemporary([folder, folder, Directory('${folder.path}/missing')]);
    expect(scan.existsSync(), false);
    expect(shared.existsSync(), false);
    expect(picked.existsSync(), false);
    expect(other.existsSync(), true);
  });

  group('the PDF', () {
    /// White rows, and black ones where [ink] says so.
    Uint8List rows(int height, bool Function(int y) ink, {int width = 4}) => Uint8List.fromList([
      for (var y = 0; y < height; y++)
        for (var x = 0; x < width; x++) ...(ink(y) && x == 1 ? [0, 0, 0, 255] : [250, 250, 250, 255]),
    ]);

    test('is cut where nothing is printed', () {
      final page = rows(100, (y) => y >= 50 && y < 95);
      expect(quietRow(page, 4, 99, 20), 99);
      expect(quietRow(page, 4, 90, 20), 49);
      expect(quietRow(page, 4, 90, 60), 90, reason: 'better a cut line than an empty page');
    });

    test('inside a marked quote it is cut between two lines', () {
      // Paper, marker, paper in every row. Letters in most of them, but not in row 70.
      const paper = [250, 252, 250, 255], marker = [255, 214, 51, 255], ink = [0, 30, 20, 255];
      final page = Uint8List.fromList([
        for (var y = 0; y < 100; y++)
          for (var x = 0; x < 12; x++)
            ...(x < 2 || x > 9
                ? paper
                : y != 70 && x.isEven
                ? ink
                : marker),
      ]);
      expect(quietRow(page, 12, 90, 50), 70);
    });

    test('a clear corner has the colour of the paper, not black', () async {
      final corner = Uint8List.fromList([
        for (var i = 0; i < 40 * 40; i++) ...(i % 40 < 20 ? [250, 252, 250, 255] : [0, 0, 0, 0]),
      ]);
      final path = '${folder.path}/c.pdf';
      File(path).writeAsBytesSync(picturePdf([pressed(corner, 40, 40)]));
      final drawn = await onPdf(() => drawPage(path, 1, 100));
      expect(drawn.pixels.where((p) => p < 240), isEmpty);
    });

    test('opens, and shows its pictures', () async {
      final red = Uint8List.fromList([
        for (var i = 0; i < 40 * 50; i++) ...[200, 0, 0, 255],
      ]);
      final file = File('${folder.path}/p.pdf')
        ..writeAsBytesSync(picturePdf([pressed(red, 40, 50), pressed(red, 40, 10)]));
      final path = file.path;
      expect(await onPdf(() => pageSizes(path)), hasLength(2));
      final drawn = await onPdf(() => drawPage(path, 1, 100));
      final middle = 4 * (20 * 100 + 50);
      expect(drawn.pixels.sublist(middle, middle + 3), [0, 0, 200]);
    });
  });
}

class PlatformExceptionLike implements Exception {}
