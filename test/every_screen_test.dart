import 'dart:async';
import 'dart:math';

import 'package:linemark/Pages/chat_screen.dart';
import 'package:linemark/Pages/documents_screen.dart';
import 'package:linemark/Pages/login_screen.dart';
import 'package:linemark/Pages/scan_screen.dart';
import 'package:linemark/Widgets/chat_drawer.dart';
import 'package:linemark/Widgets/citation_sheet.dart';
import 'package:linemark/Widgets/clipping.dart';
import 'package:linemark/Widgets/glyphs.dart';
import 'package:linemark/Widgets/line_icon.dart';
import 'package:linemark/theme.dart';
import 'package:linemark/words.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'design_test.dart' show longName, sizes;
import 'fakes.dart';

const quote = 'The tower crane may lift eight tons at most.';

/// Walks through the whole app on every size, in both languages, with normal and double text. Nothing may be cut off,
/// and each button on the way must be reachable.
void main() {
  for (final size in sizes) {
    for (final language in ['en', 'ar']) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('${size.width.round()}x${size.height.round()} $language text ${scale}x', (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearAllTestValues);

          final problems = <String>[];
          void look(String screen) {
            for (Object? e; (e = tester.takeException()) != null;) {
              problems.add('$screen: ${'$e'.split('\n').first}');
            }
          }

          final world = FakeWorld();
          addTearDown(world.dispose);
          late L10n words;

          Future<void> show(Widget home) async {
            await tester.pumpWidget(
              MaterialApp(
                key: UniqueKey(),
                locale: Locale(language),
                supportedLocales: L10n.supportedLocales,
                localizationsDelegates: L10n.localizationsDelegates,
                theme: buildTheme(Brightness.dark),
                home: Builder(
                  builder: (context) {
                    words = context.words;
                    return home;
                  },
                ),
              ),
            );
            await tester.pump(const Duration(milliseconds: 900));
          }

          /// Files and PDFium need real time.
          Future<void> until(String screen, Finder what) async {
            for (var i = 0; i < 150 && what.evaluate().isEmpty; i++) {
              await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
              await tester.pump(const Duration(milliseconds: 30));
            }
            if (what.evaluate().isEmpty) problems.add('$screen: did not come');
            await tester.pump(const Duration(milliseconds: 900));
            look(screen);
          }

          Future<void> tap(String screen, Finder button) async {
            if (button.evaluate().isEmpty) return problems.add('$screen: no button');
            await tester.ensureVisible(button.first);
            await tester.pump(const Duration(milliseconds: 300));
            if (button.hitTestable().evaluate().isEmpty) problems.add('$screen: button cannot be reached');
            await tester.tap(button.first, warnIfMissed: false);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 900));
            look(screen);
          }

          Future<void> back() async {
            await tester.binding.handlePopRoute();
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 900));
          }

          /// Looks at the screen again with the keyboard open, which takes more than half of a phone held sideways.
          Future<void> withKeyboard(String screen) async {
            tester.view.viewInsets = FakeViewPadding(bottom: min(size.height * .55, 320));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 900));
            look('$screen with the keyboard');
            tester.view.resetViewInsets();
            await tester.pump(const Duration(milliseconds: 900));
          }

          Finder icon(Glyph glyph) => find.byWidgetPredicate((w) => w is LineIcon && w.glyph == glyph);

          await show(const LoginScreen());
          look('log in');
          await tap('sign up', find.text(words.amNew));
          await withKeyboard('sign up');

          final pdf = smallPdf(['Safety on the site.', quote], pages: 3);
          await world.addDocument(
            'd1',
            longName,
            sentences: ['Safety on the site.', quote],
            pages: 3,
            page: 1,
          );
          await tester.runAsync(() => world.originals.keep('d1', pdf));
          await world.addChat('c1', 'How much can the tower crane on the northern building site lift?');
          await world.addMessage('c1', 'm1', 'How much can the crane lift?', mine: true);
          await world.addMessage(
            'c1',
            'm2',
            'It may lift **eight tons** [1]. ${'More about safety on the site. ' * 12}',
            status: 'complete',
            citations: [
              {
                'number': 1,
                'chunkId': 'd1/0',
                'documentId': 'd1',
                'documentName': longName,
                'quote': quote,
                'page': 1,
              },
            ],
          );
          final chat = world.controller();
          addTearDown(chat.dispose);
          await show(
            ChatScreen(
              chat: chat,
              documents: world.documents,
              voice: FakeVoice(),
              openLink: (_) async => true,
              onSignOut: () {},
              onDeleteAccount: () {},
            ),
          );
          await until('empty chat', find.byType(TextField));
          await withKeyboard('empty chat');
          await tap('models', find.byTooltip(words.chooseModel));
          await back();
          await tap('choose documents', find.byTooltip(words.chatUses(0)));
          await back();
          final menu = icon(Glyph.menu);
          if (menu.evaluate().isNotEmpty) await tap('menu', menu);
          final chatInMenu = find.descendant(
            of: find.byType(ChatDrawer),
            matching: find.textContaining('northern building'),
          );
          if (chatInMenu.evaluate().isEmpty) {
            final list = find.descendant(of: find.byType(ChatDrawer), matching: find.byType(Scrollable));
            await tester.fling(list.last, const Offset(0, -300), 2000);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 900));
          }
          await tap('options of the chat', find.byTooltip(words.chatOptions));
          await tap('rename', find.text(words.rename));
          await withKeyboard('rename');
          await back();
          await tap('chat', chatInMenu);
          await until('chat', find.byTooltip(words.share));
          await tap('source', find.textContaining('A very long file name').last);
          await until('source', find.byType(CitationSheet));
          // Large text can fill the sheet, so pull it up and look below.
          for (var i = 0; i < 8 && find.byType(LineView).evaluate().isEmpty; i++) {
            await tester.drag(find.byType(CitationSheet), const Offset(0, -200));
            await tester.pump(const Duration(milliseconds: 300));
          }
          await until('page of the source', find.byType(LineView));
          await tap('whole page', find.text(words.openWholePage));
          await until('whole page', find.textContaining(longName));
          await back();
          await back();
          await tap('share', find.byTooltip(words.share));
          await until('share', find.byType(Clipping));
          await back();

          await show(DocumentsScreen(controller: world.documents, scan: () async => null));
          await until('documents', find.textContaining('A very long file name'));

          final reader = FakeReader([
            readPage(['The rent is 4500? riyals', 'and is paid on? the first day', 'of each month']),
          ])..hold = Completer();
          await show(ScanScreen(pdf: smallPdf(['x']), reader: reader, onAdd: (name, pages) async => 'new'));
          await until('reading paper', find.text(words.readingPage(1, 1)));
          reader.hold!.complete();
          await until('check paper', find.text(words.startChecking));
          await tap('correct a word', find.text(words.startChecking));
          await until('correct a word', find.byType(TextField));
          await withKeyboard('correct a word');

          expect(problems, isEmpty);
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 2));
        });
      }
    }
  }
}
