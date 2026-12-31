import 'dart:io';
import 'dart:ui' as ui;

import 'package:linemark/Pages/chat_screen.dart';
import 'package:linemark/Pages/documents_screen.dart';
import 'package:linemark/Pages/login_screen.dart';
import 'package:linemark/Providers/chat_controller.dart';
import 'package:linemark/Providers/language.dart';
import 'package:linemark/Providers/message_model.dart';
import 'package:linemark/Providers/voice.dart';
import 'package:linemark/Widgets/composer.dart';
import 'package:linemark/Widgets/glyphs.dart';
import 'package:linemark/Widgets/ink_drop.dart';
import 'package:linemark/Widgets/language_sweep.dart';
import 'package:linemark/Widgets/message_bubble.dart';
import 'package:linemark/Widgets/model_sheet.dart';
import 'package:linemark/theme.dart';
import 'package:linemark/words.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  late FakeWorld world;
  late ChatController chat;
  late FakeVoice voice;
  setUp(() {
    world = FakeWorld();
    voice = FakeVoice();
  });

  void view(WidgetTester tester, Size size, {double scale = 1}) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  Widget chatPage() => ChatScreen(
    chat: chat,
    documents: world.documents,
    voice: voice,
    openLink: (_) async => true,
    onSignOut: () {},
    onDeleteAccount: () {},
  );

  /// The app with its own language, as in main.dart.
  Future<Language> show(
    WidgetTester tester,
    Widget Function() home, {
    String? code,
    bool still = false,
  }) async {
    final language = Language(File('${Directory.systemTemp.createTempSync().path}/language'));
    if (code != null) language.choose(code);
    await tester.pumpWidget(
      LanguageScope(
        language: language,
        child: ValueListenableBuilder(
          valueListenable: language,
          builder: (_, locale, _) => MaterialApp(
            locale: locale,
            localizationsDelegates: L10n.localizationsDelegates,
            supportedLocales: L10n.supportedLocales,
            theme: buildTheme(Brightness.dark),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: still),
              child: LanguageSweep(child: child!),
            ),
            home: home(),
          ),
        ),
      ),
    );
    await settle(tester);
    return language;
  }

  Future<Language> openChat(WidgetTester tester, {String? code, bool still = false}) async {
    chat = world.controller();
    addTearDown(world.dispose);
    addTearDown(chat.dispose);
    return show(tester, chatPage, code: code, still: still);
  }

  test('the chosen language is there after a restart', () async {
    final file = File('${Directory.systemTemp.createTempSync().path}/language');
    expect(Language(file).value, null);
    Language(file).choose('ar');
    expect(Language(file).value, const Locale('ar'));
    file.writeAsStringSync('xx');
    expect(Language(file).value, null);
  });

  for (final (phone, hint) in [('ar', 'اسأل أي شيء'), ('en', 'Ask anything'), ('de', 'Ask anything')]) {
    testWidgets('a phone in $phone', (tester) async {
      tester.platformDispatcher.localesTestValue = [Locale(phone)];
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await openChat(tester);
      expect(find.text(hint), findsOneWidget);
    });
  }

  testWidgets('in Arabic the page is mirrored, and an English text keeps its own direction', (tester) async {
    view(tester, const Size(400, 800));
    await world.addChat('c1', 'Leave');
    await world.addMessage('c1', 'q', 'How many days?', mine: true);
    await world.addMessage('c1', 'a', 'You get 21 days.');
    await openChat(tester, code: 'ar');
    expect(tester.getCenter(icon(Glyph.menu)).dx, greaterThan(200));
    expect(tester.getCenter(icon(Glyph.newChat)).dx, lessThan(200));
    final bubble = tester.getRect(find.byType(InkDrop));
    expect(bubble.left, lessThan(30));
    expect(bubble.right, lessThan(350));
    final answer = find.textContaining('You get 21 days.', findRichText: true).last;
    expect(Directionality.of(tester.element(answer)), TextDirection.ltr);
    // The text stands at the left, in its own direction.
    expect(tester.getRect(answer).left, lessThan(30));
  });

  testWidgets('no English is left on an Arabic screen', (tester) async {
    view(tester, const Size(400, 1600));
    world.phone.installed.clear();
    await world.addDocument('d1', 'سياسة.pdf', pages: 3);
    await openChat(tester, code: 'ar');
    void check() {
      const names =
          r'Gemma 4|OpenRouter|OpenAI( GPT-6.1 Terra)?|Linemark|PDF|Word|Wi-Fi|GB|MB|English|Google|Facebook|pdf';
      for (final t in tester.widgetList<RichText>(find.byType(RichText))) {
        final text = t.text.toPlainText();
        expect(text.replaceAll(RegExp(names), ''), isNot(matches(RegExp('[A-Za-z]{2}'))), reason: text);
      }
      for (final t in tester.widgetList<Tooltip>(find.byType(Tooltip))) {
        expect((t.message ?? '').replaceAll(RegExp(names), ''), isNot(matches(RegExp('[A-Za-z]{2}'))));
      }
    }

    check();
    await tester.tap(find.byType(ModelButton));
    await settle(tester);
    check();
    expect(find.text('متاح: بقي 42 سؤالًا مجانيًا اليوم'), findsOneWidget);
    Navigator.of(tester.element(find.byType(ModelSheet))).pop();
    await settle(tester);
    await tester.tap(icon(Glyph.menu));
    await settle(tester);
    check();
    await tester.pumpWidget(const SizedBox());
    await show(tester, () => DocumentsScreen(controller: world.documents), code: 'ar');
    check();
    await tester.pumpWidget(const SizedBox());
    await show(tester, () => const LoginScreen(), code: 'ar');
    check();
  });

  for (final code in ['ar', 'en']) {
    testWidgets('small screen, large text, $code', (tester) async {
      view(tester, const Size(320, 640), scale: 2);
      await world.addDocument('d1', 'سياسة الإجازات والعمل الإضافي في الشركة.pdf', pages: 3);
      await openChat(tester, code: code);
      await tester.tap(icon(Glyph.menu));
      await settle(tester);
      await tester.pumpWidget(const SizedBox());
      await show(tester, () => DocumentsScreen(controller: world.documents), code: code);
      await tester.pumpWidget(const SizedBox());
      await show(tester, () => const LoginScreen(), code: code);
      expect(tester.takeException(), null);
    });
  }

  testWidgets('the side panel changes the language, and a stroke sweeps over the old page', (tester) async {
    view(tester, const Size(400, 800));
    final language = await openChat(tester);
    await tester.tap(icon(Glyph.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(LanguageSwitch));
    await tester.pump();
    expect(language.value, const Locale('ar'));
    expect(find.text('محادثة جديدة'), findsWidgets); // the new page is there at once
    CustomPaint sweep() => tester.widget(find.byKey(const ValueKey('sweep')));
    await tester.pump(const Duration(milliseconds: 300));
    final painter = sweep().foregroundPainter! as SweepPainter;
    expect(painter.time.value, inExclusiveRange(0, 1));
    expect(painter.fromRight, true);
    // The old page is on the side that the stroke has not reached.
    expect(painter.old(const Size(400, 800)).contains(const Offset(1, 400)), true);
    expect(painter.old(const Size(400, 800)).contains(const Offset(399, 400)), false);
    await tester.pump(const Duration(milliseconds: 310));
    await tester.pump();
    expect(find.byKey(const ValueKey('sweep')), findsNothing);
    await tester.tap(find.byType(LanguageSwitch));
    await tester.pump(const Duration(milliseconds: 16));
    expect(language.value, const Locale('en'));
    expect((sweep().foregroundPainter! as SweepPainter).fromRight, false);
    await tester.pumpAndSettle();
  });

  testWidgets('no sweep with less movement', (tester) async {
    view(tester, const Size(400, 800));
    await openChat(tester, still: true);
    await tester.tap(icon(Glyph.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(LanguageSwitch));
    await tester.pump();
    expect(find.byKey(const ValueKey('sweep')), findsNothing);
    expect(find.text('محادثة جديدة'), findsWidgets);
  });

  testWidgets('the language can also be changed before signing in', (tester) async {
    view(tester, const Size(400, 900));
    await show(tester, () => const LoginScreen());
    await tester.tap(find.byType(LanguageSwitch));
    await tester.pumpAndSettle();
    expect(find.text('تسجيل الدخول'), findsOneWidget);
  });

  testWidgets('the microphone listens in the language of the app', (tester) async {
    await openChat(tester, code: 'ar');
    await tester.tap(find.descendant(of: find.byType(Composer), matching: icon(Glyph.microphone)));
    await tester.pump();
    expect(voice.language, 'ar');
  });

  test('the voice for a language', () {
    const ids = ['en_GB', 'ar_EG', 'ar_SA', 'en_US'];
    expect(Voice.voiceFor('ar', ids, 'en_US'), 'ar_EG');
    expect(Voice.voiceFor('en', ids, 'en_US'), 'en_US');
    expect(Voice.voiceFor('ar', ['en-US', 'ar-SA'], null), 'ar-SA');
    expect(Voice.voiceFor('ar', ['en_US'], 'en_US'), null);
  });

  testWidgets('only icons that point are mirrored', (tester) async {
    Future<List<int>> picture(Glyph glyph, {required bool mirrored}) async {
      final recorder = ui.PictureRecorder();
      GlyphPainter(
        glyph,
        const AlwaysStoppedAnimation(0),
        ink: Colors.green,
        marker: Colors.yellow,
        onMarker: Colors.black,
        mirrored: mirrored,
      ).paint(Canvas(recorder), const Size.square(48));
      final image = await recorder.endRecording().toImage(48, 48);
      return (await image.toByteData())!.buffer.asUint8List();
    }

    await tester.runAsync(() async {
      expect(await picture(Glyph.back, mirrored: true), isNot(await picture(Glyph.back, mirrored: false)));
      expect(await picture(Glyph.copy, mirrored: true), await picture(Glyph.copy, mirrored: false));
      expect(await picture(Glyph.check, mirrored: true), await picture(Glyph.check, mirrored: false));
    });
  });

  testWidgets('the name of a file keeps its own direction', (tester) async {
    view(tester, const Size(412, 915));
    const message = Message(
      messageId: 'a',
      message: 'Yes [1].',
      isSentByMe: false,
      citations: [
        Citation(
          number: 1,
          chunkId: 'd/0',
          documentId: 'd',
          documentName: '2024 report.pdf',
          quote: 'q',
          page: 1,
        ),
      ],
    );
    await show(
      tester,
      () => const Scaffold(body: MessageBubble(message: message)),
      code: 'ar',
      still: true,
    );
    expect(tester.widget<Text>(find.text('2024 report.pdf')).textDirection, TextDirection.ltr);
  });
}
