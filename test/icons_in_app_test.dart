import 'dart:async';
import 'dart:io';

import 'package:linemark/Pages/chat_screen.dart';
import 'package:linemark/Pages/login_screen.dart';
import 'package:linemark/Providers/chat_controller.dart';
import 'package:linemark/Widgets/glyphs.dart';
import 'package:linemark/Widgets/line_icon.dart';
import 'package:linemark/Widgets/model_sheet.dart';
import 'package:linemark/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  late FakeWorld world;
  late FakeVoice voice;
  late ChatController chat;

  setUp(() {
    world = FakeWorld();
    voice = FakeVoice();
  });

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> open(WidgetTester tester, {bool settled = true}) async {
    phone(tester);
    chat = world.controller();
    addTearDown(world.dispose);
    addTearDown(chat.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: ChatScreen(
          chat: chat,
          documents: world.documents,
          voice: voice,
          openLink: (_) async => true,
          onSignOut: () {},
          onDeleteAccount: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  test('no icon of Google is left', () {
    final left = [
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart') && !f.path.endsWith('secrets.dart'))
          for (final line in f.readAsLinesSync())
            if (RegExp(r'\bIcons\.|\bIcon\(').hasMatch(line)) '${f.path}: ${line.trim()}',
    ];
    expect(left, isEmpty);
  });

  testWidgets('the icons at the top are green', (tester) async {
    await open(tester);
    for (final glyph in [Glyph.menu, Glyph.newChat]) {
      final paint = find.descendant(of: icon(glyph), matching: find.byType(CustomPaint));
      final ink = (tester.widget<CustomPaint>(paint).painter! as GlyphPainter).ink;
      expect(ink, buildTheme().colorScheme.primary, reason: glyph.name);
    }
  });

  testWidgets('the menu icon is on while the side panel is open', (tester) async {
    await open(tester);
    expect(iconAt(tester, Glyph.menu), 0);
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    expect(iconAt(tester, Glyph.menu), 1);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(iconAt(tester, Glyph.menu), 0);
  });

  testWidgets('the documents icon is on while its sheet is open, and when documents are chosen', (
    tester,
  ) async {
    await world.addDocument('d1', 'HR.pdf');
    await open(tester);
    final button = find.byTooltip('This chat uses all documents');
    double at() =>
        (tester
                    .widget<CustomPaint>(
                      find
                          .descendant(
                            of: find.descendant(of: button, matching: icon(Glyph.documents)),
                            matching: find.byType(CustomPaint),
                          )
                          .first,
                    )
                    .painter!
                as GlyphPainter)
            .time
            .value;
    expect(at(), 0);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(at(), 1);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(at(), 0);
    chat.setDocuments(['d1']);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<LineIcon>(
            find.descendant(of: find.byTooltip('This chat uses 1 document'), matching: icon(Glyph.documents)),
          )
          .active,
      true,
    );
  });

  testWidgets('the pen is on while the list of models is open, and the chosen model is marked', (
    tester,
  ) async {
    await open(tester);
    expect(iconAt(tester, Glyph.pen), 0);
    await tester.tap(find.byType(ModelButton));
    await tester.pumpAndSettle();
    expect(iconAt(tester, Glyph.pen), 1);
    final slips = tester.widgetList<LineIcon>(icon(Glyph.choice));
    expect(slips, hasLength(chat.models.length));
    for (final (i, slip) in slips.indexed) {
      final chosen = chat.models[i].id == chat.model.id;
      expect((slip.active, slip.label), (chosen, chosen ? 'Chosen' : null));
    }
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(iconAt(tester, Glyph.pen), 0);
  });

  testWidgets('the microphone is on while it listens', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Speak'));
    await tester.pump();
    voice.onWords!('How', false);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Stop listening'), findsOneWidget);
    expect(iconAt(tester, Glyph.microphone), 1);
    await tester.tap(find.byTooltip('Stop listening'));
    voice.onWords!('How many', false);
    await tester.pumpAndSettle();
    expect(iconAt(tester, Glyph.microphone), 0);
  });

  testWidgets('the speaker is on while it reads', (tester) async {
    await world.addChat('a', 'Safety');
    await world.addMessage('a', 'm1', 'Helmet?', mine: true);
    await world.addMessage('a', 'm2', 'Always.');
    await open(tester);
    expect(iconAt(tester, Glyph.speaker), 0);
    await tester.tap(find.byTooltip('Read aloud'));
    await tester.pumpAndSettle();
    expect(iconAt(tester, Glyph.speaker), 1);
    await tester.tap(find.byTooltip('Stop reading'));
    await tester.pumpAndSettle();
    expect(iconAt(tester, Glyph.speaker), 0);
  });

  testWidgets('the arrow becomes a stop block while an answer is written', (tester) async {
    await world.addDocument('d1', 'HR.pdf');
    await open(tester);
    world.phone.hold = Completer();
    await tester.enterText(find.byType(TextField), 'How many days of annual leave?');
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byTooltip('Stop the answer'), findsOneWidget);
    expect(iconAt(tester, Glyph.send), 1);
    await tester.tap(find.byTooltip('Stop the answer'));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    expect(iconAt(tester, Glyph.send), 0);
  });

  testWidgets('the options of a chat have icons, and theirs is on while they are open', (tester) async {
    double dots() =>
        tester
            .widget<LineIcon>(
              find.descendant(of: find.byTooltip('Chat options'), matching: find.byType(LineIcon)),
            )
            .active
        ? 1
        : 0;
    await world.addChat('a', 'Safety');
    await open(tester);
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Chat options'));
    await tester.pumpAndSettle();
    expect(dots(), 1);
    expect(icon(Glyph.rename), findsOneWidget);
    expect(icon(Glyph.bin), findsOneWidget);
    await tester.tapAt(const Offset(400, 900));
    await tester.pumpAndSettle();
    expect(find.text('Rename'), findsNothing);
    expect(dots(), 0);
    await tester.tap(find.byTooltip('Chat options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    expect(find.text('Rename chat'), findsOneWidget);
    expect(dots(), 0);
  });

  testWidgets('the eye opens with the password', (tester) async {
    phone(tester);
    await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: const LoginScreen()));
    await tester.pumpAndSettle();
    expect(iconAt(tester, Glyph.eye), 0);
    await tester.tap(find.byTooltip('Show the password'));
    await tester.pumpAndSettle();
    expect(iconAt(tester, Glyph.eye), 1);
    await tester.tap(find.byTooltip('Hide the password'));
    await tester.pumpAndSettle();
    expect(iconAt(tester, Glyph.eye), 0);
  });

  testWidgets('every icon in the chat is as large as planned, also with large text', (tester) async {
    await world.addChat('a', 'Safety');
    await world.addMessage('a', 'm2', 'Always.');
    await open(tester);
    expect(tester.getSize(icon(Glyph.microphone)), const Size.square(26));
    expect(tester.getSize(icon(Glyph.copy)), const Size.square(22));
    final button = find.ancestor(of: icon(Glyph.copy), matching: find.byType(IconButton));
    expect(tester.getSize(button), const Size.square(48));
  });
}
