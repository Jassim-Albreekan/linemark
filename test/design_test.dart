import 'dart:async';
import 'dart:io';

import 'package:linemark/Pages/chat_screen.dart';
import 'package:linemark/Pages/documents_screen.dart';
import 'package:linemark/Pages/login_screen.dart';
import 'package:linemark/Providers/chat_controller.dart';
import 'package:linemark/Providers/language.dart';
import 'package:linemark/Widgets/brand.dart';
import 'package:linemark/Widgets/chat_drawer.dart';
import 'package:linemark/Widgets/composer.dart';
import 'package:linemark/main.dart';
import 'package:linemark/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

/// Small and large phones, both ways up, a foldable, tablets and a desktop-size window.
const sizes = [
  Size(320, 480),
  Size(360, 740),
  Size(412, 915),
  Size(568, 320),
  Size(915, 412),
  Size(673, 841),
  Size(820, 1180),
  Size(1180, 820),
  Size(1280, 800),
];

double contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return ((x > y ? x : y) + .05) / ((x > y ? y : x) + .05);
}

const longName = 'A very long file name of the yearly report about safety on all building sites 2026.pdf';

void main() {
  testWidgets('the app is dark, whatever the phone says, also while it starts', (tester) async {
    final app = MyApp(language: Language(File('none'))).app(null);
    expect(app.themeMode, ThemeMode.dark);
    final paper = app.darkTheme!.scaffoldBackgroundColor
        .toARGB32()
        .toRadixString(16)
        .substring(2)
        .toUpperCase();
    final colors = Directory('android/app/src/main/res').listSync(recursive: true).whereType<File>();
    for (final f in colors.where((f) => f.path.endsWith('colors.xml'))) {
      expect(f.readAsStringSync(), contains('name="paper">#$paper'), reason: f.path);
    }
  });

  late FakeWorld world;
  late ChatController chat;
  setUp(() => world = FakeWorld());

  void view(WidgetTester tester, Size size, {double scale = 1}) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
  }

  Future<void> show(WidgetTester tester, Widget home, {Brightness brightness = Brightness.light}) async {
    await tester.pumpWidget(MaterialApp(theme: buildTheme(brightness), home: home));
    await tester.pumpAndSettle();
  }

  Future<void> openChat(WidgetTester tester, {Brightness brightness = Brightness.light}) async {
    chat = world.controller();
    addTearDown(world.dispose);
    addTearDown(chat.dispose);
    await show(
      tester,
      ChatScreen(
        chat: chat,
        documents: world.documents,
        voice: FakeVoice(),
        openLink: (_) async => true,
        onSignOut: () {},
        onDeleteAccount: () {},
      ),
      brightness: brightness,
    );
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  Future<void> ask(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    await settle(tester);
    final box = find.descendant(of: find.byType(Composer), matching: find.byType(TextField));
    expect(tester.widget<TextField>(box).controller!.text, isEmpty, reason: 'the question was sent');
  }

  for (final b in Brightness.values) {
    test('text is easy to read in the ${b.name} theme', () {
      final theme = buildTheme(b);
      final c = theme.colorScheme;
      for (final (name, text, on) in [
        ('ink on paper', c.onSurface, theme.scaffoldBackgroundColor),
        ('ink on sheet', c.onSurface, c.surface),
        ('soft ink on paper', c.onSurfaceVariant, theme.scaffoldBackgroundColor),
        ('soft ink on sheet', c.onSurfaceVariant, c.surface),
        ('soft ink on bubble', c.onSurfaceVariant, c.primaryContainer),
        ('action on paper', c.primary, theme.scaffoldBackgroundColor),
        ('action on sheet', c.primary, c.surface),
        ('button', c.onPrimary, c.primary),
        ('question', c.onPrimaryContainer, c.primaryContainer),
        ('marked text', c.onMarker, c.marker),
        ('error on paper', c.error, theme.scaffoldBackgroundColor),
        ('error on sheet', c.error, c.surface),
        ('message bar', c.onInverseSurface, c.inverseSurface),
      ]) {
        expect(contrast(text, on), greaterThanOrEqualTo(4.5), reason: name);
      }
    });
  }

  for (final b in Brightness.values) {
    test('icons and thin lines can be seen in the ${b.name} theme', () {
      final theme = buildTheme(b);
      final c = theme.colorScheme;
      for (final (name, line, on) in [
        ('icon on paper', c.primary, theme.scaffoldBackgroundColor),
        ('icon on sheet', c.primary, c.surface),
        ('icon on the open chat', c.primary, c.primaryContainer),
        ('cursor on paper', c.accent, theme.scaffoldBackgroundColor),
        ('cursor on sheet', c.accent, c.surface),
        ('check in a chip', c.accent, c.primaryContainer),
        ('arrow in the send button', c.onMarker, c.marker),
      ]) {
        expect(contrast(line, on), greaterThanOrEqualTo(3), reason: name);
      }
    });
  }

  test('colours are only in the theme', () {
    final other = [
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart') && !f.path.endsWith('theme.dart') && !f.path.endsWith('secrets.dart'))
          for (final line in f.readAsLinesSync())
            if (RegExp(r'Colors\.(?!transparent)|Color\(0x|Color\.from').hasMatch(line)) '${f.path}: $line',
    ];
    expect(other, isEmpty);
  });

  group('empty chat', () {
    testWidgets('without documents offers to add one', (tester) async {
      view(tester, const Size(412, 915));
      await openChat(tester);
      expect(find.text('What do you want to find?'), findsOneWidget);
      await tester.tap(find.text('Add a document'));
      await tester.pumpAndSettle();
      expect(find.byType(DocumentsScreen), findsOneWidget);
    });

    testWidgets('with documents lets the user choose where to look, and sends nothing', (tester) async {
      view(tester, const Size(412, 915));
      for (var i = 1; i <= 4; i++) {
        await world.addDocument('d$i', 'File $i.pdf');
      }
      await openChat(tester);
      expect(find.text('File 1.pdf'), findsNothing, reason: 'only the newest three');
      await tester.tap(find.text('File 4.pdf'));
      await settle(tester);
      expect(chat.documentIds, ['d4']);
      expect(find.byTooltip('This chat uses 1 document'), findsOneWidget);
      await tester.tap(find.text('All documents'));
      await settle(tester);
      expect(chat.documentIds, isEmpty);
      expect(chat.messages, isEmpty);
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      expect(find.text('Documents for this chat'), findsOneWidget);
    });

    testWidgets('shows an older document that was chosen', (tester) async {
      view(tester, const Size(412, 915));
      for (var i = 1; i <= 4; i++) {
        await world.addDocument('d$i', 'File $i.pdf');
      }
      await openChat(tester);
      chat.setDocuments(['d1']);
      await settle(tester);
      expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'File 1.pdf')).selected, true);
    });
  });

  testWidgets('a very low window does not break the sign-in page', (tester) async {
    view(tester, const Size(700, 150));
    await show(tester, const LoginScreen());
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long file name does not hide the page of a source', (tester) async {
    view(tester, const Size(320, 740));
    await world.addDocument('d1', longName, pages: 9, page: 4);
    await openChat(tester);
    await ask(tester, 'How many days of annual leave?');
    final page = find.text('p. 4');
    expect(page, findsOneWidget);
    expect(tester.getRect(page).right, lessThanOrEqualTo(320));
    expect(tester.renderObject<RenderParagraph>(page).didExceedMaxLines, false);
  });

  for (final b in Brightness.values) {
    testWidgets('the waiting marker can be seen in the ${b.name} theme', (tester) async {
      final theme = buildTheme(b);
      await tester.pumpWidget(MaterialApp(theme: theme, home: const Working()));
      final paint = find.descendant(of: find.byType(Working), matching: find.byType(CustomPaint));
      expect(paint, paints..rrect(color: theme.colorScheme.outline));
      expect(
        contrast(theme.colorScheme.outline, theme.scaffoldBackgroundColor),
        greaterThanOrEqualTo(3),
        reason: 'the rule for shapes',
      );
    });
  }

  testWidgets('the picture is only behind an empty chat', (tester) async {
    view(tester, const Size(412, 915));
    await world.addDocument('d1', 'HR.pdf');
    await openChat(tester);
    expect(tester.widget<Paper>(find.byType(Paper)).showArt, true);
    await ask(tester, 'How many days of annual leave?');
    expect(tester.widget<Paper>(find.byType(Paper)).showArt, false);
  });

  testWidgets('on a wide screen the side panel stays, and a choice keeps the page', (tester) async {
    view(tester, const Size(1180, 820));
    await world.addDocument('d1', 'HR.pdf');
    await openChat(tester);
    expect(find.byType(ChatDrawer), findsOneWidget);
    expect(find.byTooltip('Open navigation menu'), findsNothing);
    await ask(tester, 'How many days of annual leave?');
    await tester.tap(find.widgetWithText(FilledButton, 'New chat'));
    await settle(tester);
    expect(chat.chatId, null);
    await tester.tap(find.widgetWithText(ListTile, 'Annual leave days'));
    await settle(tester);
    expect(chat.chatId, isNotNull);
    expect(find.byType(ChatScreen), findsOneWidget);
    expect(find.byType(ChatDrawer), findsOneWidget);
  });

  testWidgets('the Back button of Android closes the side panel, not the app', (tester) async {
    view(tester, const Size(412, 915));
    bool? appHandlesBack;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.setFrameworkHandlesBack') appHandlesBack = call.arguments as bool;
      return null;
    });
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await openChat(tester);
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    expect(appHandlesBack, true);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ChatDrawer), findsNothing);
    expect(appHandlesBack, false);
  });

  testWidgets('a source is its own button for a screen reader', (tester) async {
    final semantics = tester.ensureSemantics();
    view(tester, const Size(412, 915));
    await world.addDocument('d1', 'HR.pdf');
    await openChat(tester);
    await ask(tester, 'How many days of annual leave?');
    final source = tester.getSemantics(find.text('HR.pdf'));
    expect(source.rect.height, 48);
    expect(source.flagsCollection.isButton, true);
    semantics.dispose();
  });

  testWidgets('waiting and stopped stand where the answer will be', (tester) async {
    view(tester, const Size(412, 915));
    await openChat(tester);
    world.phone.hold = Completer();
    await tester.enterText(find.byType(TextField), 'How many days of annual leave?');
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 100)); // it has no height in its first frame
    expect(tester.getTopLeft(find.byType(Working)).dx, 20);
    await tester.tap(find.byTooltip('Stop the answer'));
    await settle(tester);
    expect(tester.getTopLeft(find.text('Stopped')).dx, 20);
  });

  testWidgets('a phone on its side shows what you type above the keyboard', (tester) async {
    view(tester, const Size(952, 427));
    tester.view.padding = FakeViewPadding(top: 52 * tester.view.devicePixelRatio);
    addTearDown(tester.view.resetPadding);
    await openChat(tester);
    await tester.enterText(find.byType(TextField), 'How many days');
    tester.view.viewInsets = FakeViewPadding(bottom: 262 * tester.view.devicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    final field = tester.getRect(find.byType(EditableText));
    final page = tester.getRect(find.byType(SingleChildScrollView).last);
    expect(page.top, greaterThanOrEqualTo(52));
    expect(field.top, greaterThanOrEqualTo(page.top));
    expect(field.bottom, lessThanOrEqualTo(165));
    expect(find.text('How many days'), findsOneWidget);
  });

  testWidgets('chats do not paint over Sign out on a low screen', (tester) async {
    view(tester, const Size(952, 427));
    await world.addDocument('d1', 'HR.pdf');
    await openChat(tester);
    await ask(tester, 'How many days of annual leave?');
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    // The colour of a selected row is painted on the nearest Material, not in the row.
    final row = find.ancestor(of: find.byTooltip('Chat options'), matching: find.byType(ListTile));
    final paper = find.ancestor(of: row, matching: find.byType(Material)).first;
    expect(tester.getRect(paper).bottom, lessThanOrEqualTo(tester.getRect(find.text('Sign out')).top));
    expect(tester.widget<Material>(paper).clipBehavior, isNot(Clip.none));
  });

  testWidgets('typed text stays when the phone is turned or unfolded', (tester) async {
    view(tester, const Size(412, 915));
    await openChat(tester);
    await tester.enterText(find.byType(TextField), 'half a question');
    for (final size in const [Size(915, 412), Size(1180, 820), Size(412, 915)]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      expect(find.text('half a question'), findsOneWidget, reason: '$size');
    }
  });

  testWidgets('lines are never too long to read', (tester) async {
    view(tester, const Size(1280, 800));
    await world.addDocument('d1', 'HR.pdf');
    await openChat(tester);
    world.phone.answer = '${'Annual leave is 21 days and more words follow here. ' * 20}[1]';
    await ask(tester, 'How many days of annual leave?');
    expect(tester.getSize(find.textContaining('and more words')).width, lessThanOrEqualTo(textWidth));
  });

  testWidgets('Arabic answers start at the right edge, and names of files stay in line', (tester) async {
    view(tester, const Size(1280, 800));
    await world.addDocument('d1', 'HR.pdf');
    await world.addDocument('d2', 'سياسة الموارد.docx');
    await openChat(tester);
    final heading = tester.getRect(find.text('What do you want to find?'));
    await ask(tester, 'هل الجو جميل اليوم؟');
    final answer = tester.getRect(find.textContaining('مستنداتك'));
    final page = tester.getRect(find.byType(Composer));
    expect(answer.right, page.right - 20);
    expect(heading.left, page.left + 20);
    await tester.tap(find.byTooltip('This chat uses all documents'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.text('سياسة الموارد.docx')).textAlign, TextAlign.left);
  });

  testWidgets('all text has the font of the app', (tester) async {
    view(tester, const Size(412, 915));
    await world.addDocument('d1', 'HR.pdf');
    await openChat(tester);
    for (final e in find.byType(RichText).evaluate()) {
      final style = (e.widget as RichText).text.style!;
      if (style.fontFamily != 'MaterialIcons') {
        expect(style.fontFamily, 'Readex Pro', reason: '${(e.widget as RichText).text}');
      }
    }
  });

  /// Runs [body] on every screen size, in both themes, with normal and very large text.
  void everywhere(String name, Future<void> Function(WidgetTester, Brightness) body, {bool answers = false}) {
    for (final size in sizes) {
      for (final (b, scale) in [(Brightness.light, 1.0), (Brightness.dark, 2.0)]) {
        testWidgets('$name on ${size.width.toInt()}x${size.height.toInt()}, ${b.name}, text x$scale', (
          tester,
        ) async {
          final semantics = tester.ensureSemantics();
          view(tester, size, scale: scale);
          await body(tester, b);
          // Too much content for the screen fails by itself here.
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          // An answer that can be selected has its words in the parts of the text, and this rule does not look there.
          if (!answers) await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          for (final b in tester.widgetList<IconButton>(find.byType(IconButton))) {
            expect(b.tooltip, isNotNull);
          }
          semantics.dispose();
        });
      }
    }
  }

  everywhere('sign-in', (tester, b) => show(tester, const LoginScreen(), brightness: b));

  everywhere('empty chat', (tester, b) async {
    await world.addDocument('d1', longName);
    await world.addDocument('d2', 'سياسة الموارد البشرية.docx');
    await openChat(tester, brightness: b);
  });

  everywhere('chat with the keyboard open', (tester, b) async {
    await world.addDocument('d1', longName, pages: 9, page: 4);
    world.phone.answer = 'Annual leave is 21 days [1]. Unused days move to the next year [2].';
    await openChat(tester, brightness: b);
    await ask(tester, 'How many days of annual leave, and what about unused days?');
    tester.view.viewInsets = FakeViewPadding(bottom: tester.view.physicalSize.height * .45);
    await tester.enterText(find.byType(TextField), 'one\ntwo\nthree\nfour\nfive\nsix');
    await tester.pumpAndSettle();
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
  }, answers: true);

  everywhere('side panel', (tester, b) async {
    await world.addDocument('d1', longName);
    await openChat(tester, brightness: b);
    await ask(tester, 'How many days of annual leave?');
    if (find.byType(ChatDrawer).evaluate().isEmpty) {
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
    }
    expect(find.text('Sign out'), findsOneWidget);
  }, answers: true);

  everywhere('documents', (tester, b) async {
    await world.addDocument('d1', longName, pages: 120);
    await world.addDocument('d2', 'سياسة الموارد البشرية.docx');
    addTearDown(world.dispose);
    await show(tester, DocumentsScreen(controller: world.documents), brightness: b);
  });

  everywhere('documents, when the AI is missing and its download failed', (tester, b) async {
    await world.addDocument('d1', longName, pages: 120);
    world.phone.installed.clear();
    world.phone.problem = 'The download stopped. Check the internet connection and the free space.';
    addTearDown(world.dispose);
    await show(tester, DocumentsScreen(controller: world.documents), brightness: b);
  });

  everywhere('model list', (tester, b) async {
    await openChat(tester, brightness: b);
    await tester.tap(find.byTooltip('Choose the AI model'));
    await tester.pumpAndSettle();
  });

  everywhere('document choice', (tester, b) async {
    await world.addDocument('d1', longName);
    await openChat(tester, brightness: b);
    await tester.tap(find.byTooltip('This chat uses all documents'));
    await tester.pumpAndSettle();
  });
}
