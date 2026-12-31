import 'dart:async';
import 'dart:convert';

import 'package:linemark/Pages/chat_screen.dart';
import 'package:linemark/Pages/documents_screen.dart';
import 'package:linemark/Pages/login_screen.dart';
import 'package:linemark/Providers/chat_controller.dart';
import 'package:linemark/Providers/message_model.dart';
import 'package:linemark/Widgets/brand.dart';
import 'package:linemark/Widgets/citation_sheet.dart';
import 'package:linemark/Widgets/common.dart';
import 'package:linemark/Widgets/glyphs.dart';
import 'package:linemark/Widgets/ink_drop.dart';
import 'package:linemark/Widgets/message_bubble.dart';
import 'package:linemark/Widgets/model_sheet.dart';
import 'package:linemark/Widgets/movement.dart';
import 'package:linemark/Widgets/voice_bars.dart';
import 'package:linemark/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

/// How much of [f] can be seen, through all fades around it.
double opacityOf(WidgetTester tester, Finder f) => tester
    .widgetList<FadeTransition>(find.ancestor(of: f, matching: find.byType(FadeTransition)))
    .fold(1, (all, fade) => all * fade.opacity.value);

/// The colour of every letter's background, and the letters.
List<(String, Color?)> marksOf(InlineSpan span) {
  final out = <(String, Color?)>[];
  void walk(InlineSpan s, Color? over) {
    if (s is! TextSpan) return;
    final color = s.style?.backgroundColor ?? over;
    if (s.text case final text? when text.isNotEmpty) out.add((text, color));
    s.children?.forEach((c) => walk(c, color));
  }

  walk(span, null);
  return out;
}

bool _isDrop(Widget w) => w is CustomPaint && w.painter is DropPainter;

/// Where the flying drop is on the screen, or null without one.
Offset? dropOf(WidgetTester tester) {
  final drops = tester.widgetList<CustomPaint>(find.byWidgetPredicate(_isDrop));
  return drops.isEmpty ? null : (drops.single.painter! as DropPainter).place;
}

/// Where the flying number of a source is on the screen, or null without one.
Rect? numberOf(WidgetTester tester) {
  final flying = tester.widgetList<CustomPaint>(
    find.byWidgetPredicate((w) => w is CustomPaint && w.painter is NumberPainter),
  );
  return flying.isEmpty ? null : (flying.single.painter! as NumberPainter).place;
}

/// How far the ink has come in the bubble of [question], from 0 to 1.
double inkOf(WidgetTester tester, String question) =>
    (tester
                .widget<ClipPath>(
                  find.ancestor(of: find.text(question), matching: find.byType(ClipPath)).first,
                )
                .clipper!
            as InkClipper)
        .spread
        .value;

/// The bars of the voice, from the oldest to the newest.
List<Rect> barsOf(WidgetTester tester) {
  final painter =
      tester
              .widget<CustomPaint>(
                find.descendant(of: find.byType(VoiceBars), matching: find.byType(CustomPaint)),
              )
              .painter!
          as VoicePainter;
  return painter.bars(const Size(120, 24)).toList();
}

void main() {
  const frame = Duration(milliseconds: 50);
  const question = 'How many days of annual leave?';
  late FakeWorld world;
  late FakeVoice voice;
  late ChatController chat;
  setUp(() {
    world = FakeWorld();
    voice = FakeVoice();
  });

  void still(WidgetTester tester) {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }

  Future<void> open(WidgetTester tester, {bool settled = true}) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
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
    if (settled) await tester.pumpAndSettle();
  }

  /// Real time for the parts that need it, without moving the clock of the animations much.
  Future<void> work(WidgetTester tester, [int times = 6]) async {
    for (var i = 0; i < times; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 1));
    }
  }

  Future<void> send(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Send'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16)); // in the very first frame it has no height yet
  }

  group('chat', () {
    testWidgets('a new question comes out of the box and pushes the old messages up', (tester) async {
      await world.addChat('a', 'Safety');
      await world.addMessage('a', 'm1', 'Wear a helmet', mine: true);
      await world.addMessage('a', 'm2', 'Always.');
      await open(tester);
      final old = tester.getTopLeft(find.text('Always.')).dy;
      world.phone.hold = Completer();
      await send(tester, question);
      final start = tester.getTopLeft(find.text(question)).dy;
      expect(opacityOf(tester, find.text(question)), lessThan(.3));
      expect(tester.getTopLeft(find.text('Always.')).dy, closeTo(old, 30));
      await tester.pump(frame);
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.getTopLeft(find.text(question)).dy, lessThan(start - 40));
      await tester.pump(const Duration(milliseconds: 300)); // the ink
      expect(opacityOf(tester, find.text(question)), 1);
      expect(tester.getTopLeft(find.text('Always.')).dy, lessThan(old - 40));
    });

    testWidgets('a drop flies from the send button and spreads into the question', (tester) async {
      await open(tester);
      world.phone.hold = Completer();
      final button = tester.getCenter(find.byTooltip('Send'));
      await send(tester, question);
      expect(dropOf(tester)!.dx, closeTo(button.dx, 12));
      expect(dropOf(tester)!.dy, closeTo(button.dy, 12));
      expect(inkOf(tester, question), 0, reason: 'nothing to read before the drop is there');

      var last = dropOf(tester)!.dy;
      for (var i = 0; i < 4; i++) {
        await tester.pump(frame);
        expect(dropOf(tester)!.dy, lessThan(last));
        last = dropOf(tester)!.dy;
      }
      await tester.pump(const Duration(milliseconds: 100));
      expect(dropOf(tester), null, reason: 'the drop became the ink');

      final early = inkOf(tester, question);
      expect(early, inExclusiveRange(0, 1));
      expect(opacityOf(tester, find.text(question)), lessThan(1));
      await tester.pump(const Duration(milliseconds: 100));
      expect(inkOf(tester, question), greaterThan(early));
      await tester.pump(const Duration(milliseconds: 400));
      expect(inkOf(tester, question), 1);
      expect(opacityOf(tester, find.text(question)), 1);
      expect(find.byType(CustomPaint).evaluate().where((e) => _isDrop(e.widget)), isEmpty);
    });

    testWidgets('the drop hits the corner of a long question', (tester) async {
      await open(tester);
      world.phone.hold = Completer();
      final long = 'How many days of annual leave do I get in my first year? ' * 4;
      await send(tester, long.trim());
      Offset? last;
      for (var i = 0; i < 60 && dropOf(tester) != null; i++) {
        last = dropOf(tester);
        await tester.pump(const Duration(milliseconds: 5));
      }
      final corner = tester.getRect(find.byType(InkDrop)).bottomRight;
      expect((last! - corner).distance, lessThan(40));
    });

    testWidgets('a question that goes away takes its drop with it', (tester) async {
      await open(tester);
      world.phone.hold = Completer();
      await send(tester, question);
      expect(dropOf(tester), isNotNull);
      chat.newChat();
      await tester.pumpAndSettle();
      expect(dropOf(tester), null);
      expect(tester.takeException(), null);
    });

    testWidgets('a question also moves when its answer begins at once', (tester) async {
      await world.addDocument('d1', 'HR.pdf');
      await world.addChat('a', 'Safety');
      await world.addMessage('a', 'm1', 'Wear a helmet', mine: true);
      await world.addMessage('a', 'm2', 'Always.');
      await open(tester);
      world.phone.hold = Completer();
      await tester.enterText(find.byType(TextField), question);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Send'));
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
        await tester.idle(); // the AI works, but there is no new picture yet
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.text('Annual'), findsOneWidget);
      expect(opacityOf(tester, find.text(question)), lessThan(.5));
      await tester.pumpAndSettle();
      // Away and back: now it is an old message.
      final id = chat.chatId!;
      await tester.tap(find.byTooltip('Stop the answer'));
      await work(tester);
      chat.newChat();
      await tester.pumpAndSettle();
      chat.openChat(id);
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump(const Duration(milliseconds: 1));
      expect(
        tester
            .widget<Appear>(find.ancestor(of: find.text(question), matching: find.byType(Appear)).first)
            .animate,
        false,
      );
      await tester.pumpAndSettle();
    });

    testWidgets('saved messages and their sources are simply there', (tester) async {
      await world.addChat('a', 'Safety');
      await world.addMessage('a', 'm1', 'Helmet?', mine: true);
      await world.addMessage(
        'a',
        'm2',
        'Always [1].',
        citations: [
          {'number': 1, 'chunkId': 'd1/0', 'documentId': 'd1', 'documentName': 'HR.pdf', 'quote': 'x'},
        ],
      );
      await open(tester, settled: false);
      for (var i = 0; i < 20 && find.text('HR.pdf').evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 1));
      }
      double own(Finder f) => tester
          .widgetList<FadeTransition>(
            find.descendant(
              of: find.byType(MessageBubble),
              matching: find.ancestor(of: f, matching: find.byType(FadeTransition)),
            ),
          )
          .fold(1, (all, fade) => all * fade.opacity.value);
      expect(own(find.text('HR.pdf')), 1);
      expect(own(find.byTooltip('Copy')), 1);
    });

    testWidgets('the sources of a new answer come after it, one by one', (tester) async {
      await world.addDocument('d1', 'HR.pdf');
      await world.addDocument('d2', 'Rules.pdf', sentences: ['Employees get annual leave of many days.']);
      world.phone.answer = 'Annual leave is 21 days [1]. More is there [2].';
      await open(tester);
      final hold = world.phone.hold = Completer();
      await send(tester, question);
      await work(tester);
      await tester.pumpAndSettle();
      hold.complete();
      for (var i = 0; i < 30 && find.text('HR.pdf').evaluate().isEmpty; i++) {
        await work(tester, 1);
      }
      final sources = [find.text('HR.pdf'), find.text('Rules.pdf')]
        ..sort((a, b) => tester.getTopLeft(a).dy.compareTo(tester.getTopLeft(b).dy));
      await tester.pump(const Duration(milliseconds: 120));
      expect(opacityOf(tester, sources.first), greaterThan(opacityOf(tester, sources.last)));
      await tester.pumpAndSettle();
      expect(opacityOf(tester, sources.last), 1);
    });

    testWidgets('the waiting marker makes room for the first words', (tester) async {
      Future<void> show(String text) => tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: MessageBubble(
              message: Message(messageId: 'a', message: text, isSentByMe: false, status: 'streaming'),
            ),
          ),
        ),
      );
      await show('');
      expect(find.byType(Working), findsOneWidget);
      await show('Annual');
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byType(Working), findsOneWidget, reason: 'it fades out');
      expect(find.text('Annual'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byType(Working), findsNothing);
    });

    testWidgets('send can be stopped in the middle of the movement', (tester) async {
      await open(tester);
      world.phone.hold = Completer();
      await send(tester, question);
      await tester.pump(const Duration(milliseconds: 30));
      await tester.tap(find.byTooltip('Stop the answer'));
      await work(tester);
      await tester.pumpAndSettle();
      expect(find.text('Stopped'), findsOneWidget);
      expect(find.byTooltip('Send'), findsOneWidget);
    });

    testWidgets('Copy shows a check for a moment', (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (_) async => null,
      );
      await world.addChat('a', 'Safety');
      await world.addMessage('a', 'm2', 'Always.');
      await open(tester);
      await tester.tap(find.byTooltip('Copy'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Copied'), findsOneWidget);
      expect(iconAt(tester, Glyph.copy), 1);
      await tester.pump(const Duration(milliseconds: 1500));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Copy'), findsOneWidget);
      expect(iconAt(tester, Glyph.copy), 0);
    });

    testWidgets('with less movement a question is there in the next frame', (tester) async {
      still(tester);
      await open(tester);
      world.phone.hold = Completer();
      await send(tester, question);
      await tester.pump();
      expect(opacityOf(tester, find.text(question)), 1);
      expect(inkOf(tester, question), 1);
      expect(dropOf(tester), null);
      final place = tester.getTopLeft(find.text(question));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.getTopLeft(find.text(question)), place);
      await tester.tap(find.byTooltip('Stop the answer'));
      await work(tester);
    });
  });

  group('question box', () {
    /// What the phone was told to do, such as to vibrate.
    List<String> phoneCalls(WidgetTester tester) {
      final calls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        calls.add(call.method);
        return null;
      });
      return calls;
    }

    Future<void> listen(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Speak'));
      voice.onWords!('how', false); // a fake voice does not say by itself that it listens
      await tester.pumpAndSettle();
    }

    testWidgets('bars take the place of the model name while the phone listens', (tester) async {
      await open(tester);
      expect(find.byType(VoiceBars), findsNothing);
      await listen(tester);
      expect(find.byType(VoiceBars), findsOneWidget);
      expect(find.byType(ModelButton), findsNothing);
      await tester.tap(find.byTooltip('Stop listening'));
      voice.onWords!('how many', false);
      await tester.pumpAndSettle();
      expect(find.byType(VoiceBars), findsNothing);
      expect(find.byType(ModelButton), findsOneWidget);
    });

    testWidgets('with less movement there are no bars', (tester) async {
      still(tester);
      await open(tester);
      await listen(tester);
      expect(find.byTooltip('Stop listening'), findsOneWidget);
      expect(find.byType(VoiceBars), findsNothing);
      expect(find.byType(ModelButton), findsOneWidget);
    });

    testWidgets('a loud sound makes a higher bar, and silence needs no pictures', (tester) async {
      final level = ValueNotifier(0.0);
      addTearDown(level.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Center(child: VoiceBars(level)),
        ),
      );
      List<double> heights() => [for (final b in barsOf(tester)) b.height];
      expect(heights().toSet(), hasLength(1));
      expect(tester.hasRunningAnimations, false);
      level.value = .3;
      await tester.pumpAndSettle();
      level.value = 1;
      await tester.pumpAndSettle();
      final [..., quiet, loud] = heights();
      expect(loud, greaterThan(quiet));
      expect(quiet, greaterThan(heights().first));
      expect(tester.hasRunningAnimations, false);
    });

    testWidgets('the send button changes its shape while an answer is written', (tester) async {
      await open(tester);
      double corner() {
        final button = find.ancestor(of: icon(Glyph.send), matching: find.byType(Material));
        final shape = tester.widget<Material>(button.first).shape! as RoundedRectangleBorder;
        return (shape.borderRadius as BorderRadius).topLeft.x;
      }

      final round = corner();
      world.phone.hold = Completer();
      await send(tester, question);
      expect(corner(), lessThan(round));
      await tester.tap(find.byTooltip('Stop the answer'));
      await work(tester);
      await tester.pumpAndSettle();
      expect(corner(), round);
    });

    testWidgets('send and record can be felt', (tester) async {
      final calls = phoneCalls(tester);
      await open(tester);
      await tester.tap(find.byTooltip('Speak'));
      await tester.pump();
      expect(calls.where((c) => c == 'HapticFeedback.vibrate'), hasLength(1));
      voice.listening = false;
      await send(tester, question);
      expect(calls.where((c) => c == 'HapticFeedback.vibrate'), hasLength(2));
      await work(tester);
      await tester.pumpAndSettle();
    });

    testWidgets('a button gets rounder while it is pressed', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Center(
            child: FilledButton(onPressed: () {}, child: const Text('a')),
          ),
        ),
      );
      double corner() =>
          ((tester
                              .widget<Material>(
                                find.ancestor(of: find.text('a'), matching: find.byType(Material)).first,
                              )
                              .shape!
                          as RoundedRectangleBorder)
                      .borderRadius
                  as BorderRadius)
              .topLeft
              .x;
      expect(corner(), 14);
      final finger = await tester.startGesture(tester.getCenter(find.text('a')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(corner(), 22);
      await finger.up();
      await tester.pumpAndSettle();
      expect(corner(), 14);
    });
  });

  group('documents and chats', () {
    Future<void> openDocuments(WidgetTester tester, {String? file}) async {
      addTearDown(world.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: DocumentsScreen(
            controller: world.documents,
            pick: () async =>
                file == null ? null : (name: file, bytes: utf8.encode('Employees get 21 days.')),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('the lid of the bin is open while the app asks', (tester) async {
      await world.addDocument('d1', 'HR.pdf');
      await openDocuments(tester);
      expect(iconAt(tester, Glyph.bin), 0);
      await tester.tap(find.byTooltip('Delete HR.pdf'));
      await tester.pumpAndSettle();
      expect(iconAt(tester, Glyph.bin), 1);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(iconAt(tester, Glyph.bin), 0);
      expect(find.text('HR.pdf'), findsOneWidget);
    });

    testWidgets('a deleted document is crossed out before it goes', (tester) async {
      await world.addDocument('d1', 'HR.pdf');
      await world.addDocument('d2', 'Rules.pdf');
      await openDocuments(tester);
      await tester.tap(find.byTooltip('Delete HR.pdf'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Delete'));
      await tester.pump();
      await tester.pump(frame);
      await tester.pump(frame);
      expect(opacityOf(tester, find.text('HR.pdf')), 1, reason: 'first the line, then it closes');
      await tester.pumpAndSettle();
      expect(find.text('HR.pdf'), findsNothing);
      expect(find.text('Rules.pdf'), findsOneWidget);
    });

    testWidgets('a new document opens at the top, and a check says that it is ready', (tester) async {
      await world.addDocument('d1', 'Old.pdf');
      final reading = world.phone.holdReading = Completer();
      await openDocuments(tester, file: 'New.txt');
      await tester.tap(find.text('Add a document'));
      for (var i = 0; i < 40 && find.text('New.txt').evaluate().isEmpty; i++) {
        await work(tester, 1);
      }
      expect(opacityOf(tester, find.text('New.txt')), lessThan(1));
      expect(icon(Glyph.check), findsNothing);
      reading.complete();
      for (var i = 0; i < 40 && find.text('Ready').evaluate().isEmpty; i++) {
        await work(tester, 1);
      }
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.text('New.txt')).dy,
        lessThan(tester.getTopLeft(find.text('Old.pdf')).dy),
      );
      expect(icon(Glyph.check), findsOneWidget);
      final page = find.ancestor(of: icon(Glyph.check), matching: find.byType(ClipRRect)).first;
      expect(tester.getSize(icon(Glyph.check)), const Size.square(26));
      expect(tester.getCenter(icon(Glyph.check)), tester.getCenter(page));
      await tester.pump(const Duration(milliseconds: 1500));
      await tester.pumpAndSettle();
      expect(icon(Glyph.check), findsNothing);
      expect(find.text('TXT'), findsOneWidget);
    });

    testWidgets('the circle on the button can be seen while a file is read', (tester) async {
      final reading = world.phone.holdReading = Completer();
      await openDocuments(tester, file: 'New.txt');
      await tester.tap(find.text('Add a document'));
      final circle = find.descendant(
        of: find.byType(FloatingActionButton),
        matching: find.byType(CircularProgressIndicator),
      );
      await tester.pump();
      final colors = Theme.of(tester.element(circle)).colorScheme;
      final color = tester.widget<CircularProgressIndicator>(circle).color ?? colors.accent;
      final (a, b) = (color.computeLuminance() + .05, colors.primary.computeLuminance() + .05);
      expect(a > b ? a / b : b / a, greaterThan(3));
      reading.complete();
      await work(tester, 10);
      await tester.pumpAndSettle();
    });

    testWidgets('saved documents show no check', (tester) async {
      await world.addDocument('d1', 'Old.pdf');
      await openDocuments(tester);
      expect(icon(Glyph.check), findsNothing);
    });

    testWidgets('a deleted chat is crossed out, and the phone vibrates', (tester) async {
      await world.addChat('a', 'Safety');
      await world.addChat('b', 'Leave');
      await open(tester);
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      final calls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        calls.add(call.method);
        return null;
      });
      Finder row(String title) => find.widgetWithText(ListTile, title);
      await tester.tap(find.descendant(of: row('Safety'), matching: find.byTooltip('Chat options')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Delete'));
      expect(calls, contains('HapticFeedback.vibrate'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(row('Safety'), findsOneWidget);
      expect(
        find.descendant(of: row('Safety'), matching: find.byType(CustomPaint)).evaluate().where((e) {
          return (e.widget as CustomPaint).foregroundPainter != null;
        }),
        hasLength(1),
      );
      await tester.pumpAndSettle();
      expect(row('Safety'), findsNothing);
      expect(row('Leave'), findsOneWidget);
    });
  });

  group('first pages', () {
    Future<void> openLogin(WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: const LoginScreen()));
    }

    testWidgets('the lines of the sign-in come one after the other', (tester) async {
      await openLogin(tester);
      await tester.pump(const Duration(milliseconds: 90));
      expect(
        opacityOf(tester, find.textContaining('see the exact line')),
        greaterThan(opacityOf(tester, find.text('Log in'))),
      );
      await tester.pumpAndSettle();
      expect(opacityOf(tester, find.text('Log in')), 1);
    });

    testWidgets('a refused log in shakes its button', (tester) async {
      await openLogin(tester);
      await tester.pumpAndSettle();
      final place = tester.getCenter(find.text('Log in'));
      await tester.tap(find.text('Log in')); // without an email
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.getCenter(find.text('Log in')).dx, isNot(place.dx));
      await tester.pumpAndSettle();
      expect(tester.getCenter(find.text('Log in')).dx, place.dx);
    });

    testWidgets('the form grows smoothly for a new account', (tester) async {
      await openLogin(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('I am new here, create an account'));
      await tester.pump();
      final first = tester.getCenter(find.text('Create account')).dy;
      await tester.pump(const Duration(milliseconds: 60));
      final middle = tester.getCenter(find.text('Create account')).dy;
      expect(middle, isNot(first));
      // The old and the new title are never both readable.
      expect(opacityOf(tester, find.text('Create your account')), lessThan(.5));
      await tester.pumpAndSettle();
      expect(tester.getCenter(find.text('Create account')).dy, isNot(middle));
      expect(find.text('Ask your documents, see the exact line'), findsNothing);
      expect(find.text('Create your account'), findsOneWidget);
    });

    testWidgets('with less movement the pages are finished in their first frame', (tester) async {
      still(tester);
      for (final (open, texts) in [
        (() => openLogin(tester), ['Ask your documents, see the exact line', 'Log in']),
        (() => open(tester, settled: false), ['What do you want to find?']),
      ]) {
        await open();
        for (final text in texts) {
          expect(opacityOf(tester, find.text(text)), 1);
          final place = tester.getTopLeft(find.text(text));
          await tester.pump(const Duration(seconds: 1));
          expect(tester.getTopLeft(find.text(text)), place);
        }
      }
    });
  });

  group('wet ink', () {
    const ink = Color(0xFF000000);
    for (final text in [
      'One two three four five',
      'مدة الإجازة السنوية هي 21 يوماً',
      'One',
      'a b',
      '  x  y ',
    ]) {
      test('"$text" stays the same, and only changes colour at spaces', () {
        final spans = wetInk(text, ink);
        expect(spans.map((s) => s.text).join(), text);
        for (final s in spans.take(spans.length - 1)) {
          expect(s.text!.isEmpty || s.text!.endsWith(' '), true);
        }
      });
    }

    test('the newest word is the palest', () {
      final alphas = [for (final s in wetInk('one two three four', ink)) s.style?.color?.a ?? 1];
      expect(alphas, [1, closeTo(.75, .01), closeTo(.5, .01), closeTo(.3, .01)]);
    });
  });

  group('the source sheet', () {
    Future<void> sheet(WidgetTester tester, String passage, String quote, {Offset? from}) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: CitationSheet(
              citation: Citation(
                number: 1,
                chunkId: 'c',
                documentId: 'd',
                documentName: 'HR.pdf',
                quote: quote,
              ),
              loadPassage: (_) async => passage,
              from: from,
            ),
          ),
        ),
      );
      await tester.pump();
    }

    List<(String, Color?)> marks(WidgetTester tester) =>
        marksOf(tester.widget<SelectableText>(find.byType(SelectableText)).textSpan!);
    final marker = buildTheme().colorScheme.marker;
    String marked(WidgetTester tester) => [
      for (final (text, color) in marks(tester))
        if (color == marker) text,
    ].join();

    for (final (passage, quote) in [
      (
        'First line. Employees get 21 days of annual leave. Last line.',
        'Employees get 21 days of annual leave.',
      ),
      ('السطر الأول. مدة الإجازة السنوية هي 21 يوماً. النهاية.', 'مدة الإجازة السنوية هي 21 يوماً.'),
    ]) {
      testWidgets('the marker runs over "$quote"', (tester) async {
        await sheet(tester, passage, quote);
        expect(marked(tester), isEmpty);
        var last = '';
        while (tester.hasRunningAnimations) {
          await tester.pump(const Duration(milliseconds: 30));
          final now = marked(tester);
          expect(now.length, greaterThanOrEqualTo(last.length));
          expect(quote, startsWith(now));
          if (now.length < quote.length) expect(now.isEmpty || now.endsWith(' '), true, reason: now);
          expect(marks(tester).map((m) => m.$1).join(), passage);
          last = now;
        }
        expect(last, quote);
        expect(marks(tester).length, 3, reason: 'one piece again, without seams');
      });
    }

    testWidgets('a quote far down is brought into view', (tester) async {
      const quote = 'The quoted line is here.';
      await sheet(tester, '${'Many other words stand before it. ' * 60}$quote And after.', quote);
      final list = tester.state<ScrollableState>(find.byType(Scrollable).first);
      expect(list.position.pixels, 0);
      await tester.pumpAndSettle();
      expect(list.position.pixels, greaterThan(200));
      expect(marked(tester), quote);
    });

    testWidgets('the keyboard stays away when a source is closed', (tester) async {
      await world.addDocument('d1', 'HR.pdf');
      await open(tester);
      await tester.showKeyboard(find.byType(TextField));
      await send(tester, question);
      await work(tester);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, false);
      await tester.tap(find.text('HR.pdf'));
      await tester.pumpAndSettle();
      Navigator.pop(tester.element(find.byType(CitationSheet)));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, false);
    });

    /// Opens a sheet from a tap at [from], as the chat does.
    Future<void> openFrom(
      WidgetTester tester,
      Offset? from,
      String passage,
      String quote, {
      Duration late = Duration.zero,
    }) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: const Scaffold()));
      unawaited(
        openSheet<void>(
          tester.element(find.byType(Scaffold)),
          CitationSheet(
            citation: Citation(
              number: 3,
              chunkId: 'c',
              documentId: 'd',
              documentName: 'HR.pdf',
              quote: quote,
            ),
            loadPassage: (_) async {
              if (late > Duration.zero) await Future<void>.delayed(late);
              return passage;
            },
            from: from,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    /// The box of the first word of [quote] on the screen.
    Rect firstWord(WidgetTester tester, String quote) {
      final lines = tester.state<EditableTextState>(find.byType(EditableText)).renderEditable;
      final at = lines.plainText.indexOf(quote);
      final box = lines
          .getBoxesForSelection(TextSelection(baseOffset: at, extentOffset: at + quote.indexOf(' ')))
          .first
          .toRect();
      return box.shift(lines.localToGlobal(Offset.zero));
    }

    const from = Offset(33, 700);
    for (final (language, passage, quote) in [
      (
        'an English',
        'First line. Employees get 21 days of annual leave. Last line.',
        'Employees get 21 days of annual leave.',
      ),
      (
        'an Arabic',
        'السطر الأول. مدة الإجازة السنوية هي 21 يوماً. النهاية.',
        'مدة الإجازة السنوية هي 21 يوماً.',
      ),
    ]) {
      testWidgets('the tapped number flies to the first word of $language quote', (tester) async {
        await openFrom(tester, from, passage, quote);
        expect((numberOf(tester)!.center - from).distance, lessThan(30));
        var last = numberOf(tester)!;
        while (numberOf(tester) != null) {
          expect(marked(tester), isEmpty, reason: 'the marker waits for the number');
          last = numberOf(tester)!;
          await tester.pump(const Duration(milliseconds: 8));
        }
        final word = firstWord(tester, quote);
        expect((last.center - word.center).distance, lessThan(12));
        expect(last.width, closeTo(word.width, 12));
        await tester.pump(const Duration(milliseconds: 16));
        expect(marked(tester), startsWith(quote.split(' ').first));
        await tester.pumpAndSettle();
        expect(marked(tester), quote);
      });
    }

    testWidgets('a passage that comes late gets no flight', (tester) async {
      await openFrom(tester, from, 'a b c d e', 'c d', late: const Duration(seconds: 1));
      for (var i = 0; i < 40; i++) {
        expect(numberOf(tester), null);
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      expect(marked(tester), 'c d');
    });

    testWidgets('a passage that comes while the sheet closes gets no flight', (tester) async {
      await openFrom(tester, from, 'a b c d e', 'c d', late: const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 950));
      Navigator.pop(tester.element(find.byType(CitationSheet)));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(numberOf(tester), null);
      }
      await tester.pumpAndSettle();
    });

    testWidgets('a blank quote gets no flight', (tester) async {
      await openFrom(tester, from, 'a b c', ' ');
      expect(numberOf(tester), null);
      await tester.pumpAndSettle();
      expect(tester.takeException(), null);
    });

    testWidgets('without a tap position the sheet opens without a flight', (tester) async {
      await openFrom(tester, null, 'a b c d e', 'c d');
      expect(numberOf(tester), null);
      await tester.pumpAndSettle();
      expect(marked(tester), 'c d');
    });

    testWidgets('a quote that is not in the passage gets no flight', (tester) async {
      await openFrom(tester, from, 'a b c d e', 'x y');
      expect(numberOf(tester), null);
      await tester.pumpAndSettle();
    });

    testWidgets('the sheet can be closed while the number flies', (tester) async {
      await openFrom(tester, from, 'a b c d e', 'c d');
      await tester.pump(const Duration(milliseconds: 100));
      expect(numberOf(tester), isNotNull);
      Navigator.pop(tester.element(find.byType(CitationSheet)));
      await tester.pumpAndSettle();
      expect(numberOf(tester), null);
      expect(tester.takeException(), null);
    });

    testWidgets('both numbers of an answer know where they were tapped', (tester) async {
      await world.addDocument('d1', 'HR.pdf');
      await open(tester);
      await send(tester, question);
      await work(tester, 30);
      await tester.pumpAndSettle();
      Future<Offset?> tapped(Offset place) async {
        await tester.tapAt(place);
        await tester.pump(const Duration(milliseconds: 400)); // a tap on text waits for a second one
        final at = tester.widget<CitationSheet>(find.byType(CitationSheet)).from;
        await tester.pumpAndSettle();
        Navigator.pop(tester.element(find.byType(CitationSheet)));
        await tester.pumpAndSettle();
        return at;
      }

      final row = tester.getCenter(find.text('1'));
      expect(
        (await tapped(tester.getCenter(find.text('HR.pdf'))) ?? Offset.zero) - row,
        within(distance: 3, from: Offset.zero),
      );

      final answer = find.ancestor(
        of: find.textContaining('[1]', findRichText: true),
        matching: find.byType(SelectableText),
      );
      final lines = tester
          .state<EditableTextState>(find.descendant(of: answer.first, matching: find.byType(EditableText)))
          .renderEditable;
      final at = lines.plainText.indexOf('[1]');
      final mark = lines
          .getBoxesForSelection(TextSelection(baseOffset: at, extentOffset: at + 3))
          .first
          .toRect()
          .center;
      final place = lines.localToGlobal(mark);
      expect((await tapped(place) ?? Offset.zero) - place, within(distance: 3, from: Offset.zero));
    });

    testWidgets('it can be closed in the middle', (tester) async {
      await sheet(tester, 'a b c d e f g h i j', 'c d e f');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('with less movement the line is marked at once', (tester) async {
      still(tester);
      await sheet(tester, 'a b c d e', 'c d', from: from);
      expect(marked(tester), 'c d');
      expect(numberOf(tester), null);
    });
  });
}
