import 'dart:io';

import 'package:linemark/Pages/chat_screen.dart';
import 'package:linemark/Widgets/brand.dart';
import 'package:linemark/Widgets/composer.dart';
import 'package:linemark/Widgets/start_mark.dart';
import 'package:linemark/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

/// The corners of the yellow line on the screen, or null when the start is over.
List<Offset>? lineOf(WidgetTester tester) {
  final marks = tester.widgetList<CustomPaint>(
    find.byWidgetPredicate((w) => w is CustomPaint && w.painter is StartPainter),
  );
  return marks.isEmpty ? null : (marks.single.painter! as StartPainter).line(tester.view.physicalSize);
}

void main() {
  const phone = Size(412, 915);
  final middle = phone.center(Offset.zero);
  final foot = [for (final p in StartPainter.foot) p + middle];

  void size(WidgetTester tester, Size s) {
    tester.view.physicalSize = s;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> show(WidgetTester tester, {required bool ready, Widget page = const Scaffold()}) =>
      tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: StartMark(ready: ready, child: page),
        ),
      );

  /// Until the line has landed. Returns its last place.
  Future<List<Offset>> land(WidgetTester tester) async {
    var last = lineOf(tester)!;
    for (var ms = 0; ms < 420; ms += 10) {
      last = lineOf(tester)!;
      await tester.pump(const Duration(milliseconds: 10));
    }
    return last;
  }

  double pictureOf(WidgetTester tester) => tester
      .widget<Opacity>(find.ancestor(of: find.byType(Image), matching: find.byType(Opacity)).first)
      .opacity;

  testWidgets('the logo waits until the app is ready', (tester) async {
    size(tester, phone);
    await show(tester, ready: false);
    await tester.pump(const Duration(seconds: 5));
    expect(lineOf(tester), foot);
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), null);
  });

  for (final (name, screen, picture, center, long) in [
    ('portrait', phone, const Size(1024, 1536), const Offset(769, 295), 152),
    ('landscape', const Size(1280, 800), const Size(1536, 1024), const Offset(1283, 205), 203),
  ]) {
    testWidgets('the line becomes the marked line of the paper, $name', (tester) async {
      size(tester, screen);
      await show(tester, ready: false);
      await show(tester, ready: true, page: const Paper(child: SizedBox()));
      await tester.pump();
      await tester.pump();
      expect(pictureOf(tester), 0, reason: 'the paper comes with the line');
      final line = await land(tester);
      final box = tester.getRect(find.byType(Image));
      final zoom = box.width / picture.width;
      final goal = box.topLeft + center * zoom;
      expect(((line[0] + line[2]) / 2 - goal).distance, lessThan(3));
      expect((line[1] - line[0]).distance, closeTo(long * zoom, 3));
      expect(line[1].dy, lessThan(line[0].dy), reason: 'the marked line rises a little');
      await tester.pumpAndSettle();
      expect(pictureOf(tester), 1);
      expect(lineOf(tester), null);
    });
  }

  group('chat', () {
    late FakeWorld world;
    setUp(() => world = FakeWorld());

    Future<void> openChat(WidgetTester tester) async {
      size(tester, phone);
      await show(tester, ready: false);
      final chat = world.controller(); // only now, so that its chats are not there yet
      addTearDown(world.dispose);
      addTearDown(chat.dispose);
      await show(
        tester,
        ready: true,
        page: ChatScreen(
          chat: chat,
          documents: world.documents,
          voice: FakeVoice(),
          openLink: (_) async => true,
          onSignOut: () {},
          onDeleteAccount: () {},
        ),
      );
    }

    testWidgets('with an open chat the line goes to the question box', (tester) async {
      await world.addChat('a', 'Safety');
      await world.addMessage('a', 'm1', 'Wear a helmet', mine: true);
      await openChat(tester);
      expect(lineOf(tester), foot, reason: 'it is not known yet which chat opens');
      void nothingYet() {
        expect(find.text('What do you want to find?'), findsNothing, reason: 'the empty chat is a guess');
        expect(find.byType(CircularProgressIndicator), findsNothing, reason: 'the logo is there');
      }

      nothingYet();
      for (var i = 0; i < 20 && find.text('Wear a helmet').evaluate().isEmpty; i++) {
        nothingYet();
        await tester.pump(const Duration(milliseconds: 1));
      }
      await tester.pump();
      final line = await land(tester);
      final box = tester.getRect(
        find.descendant(of: find.byType(Composer), matching: find.byType(Material)).first,
      );
      expect(line[0].dy, closeTo(box.top, 3));
      expect(line[0].dx, closeTo(box.left + 28, 3));
      expect(line[1].dx, closeTo(box.right - 28, 3));
      await tester.pumpAndSettle();
      expect(lineOf(tester), null);
    });

    testWidgets('in a first chat it goes to the paper', (tester) async {
      await openChat(tester);
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump(const Duration(milliseconds: 1));
      final line = await land(tester);
      expect(line[0].dy, lessThan(300));
      await tester.pumpAndSettle();
      expect(pictureOf(tester), 1);
    });
  });

  /// Pictures until the start is over. Returns how long it took.
  Future<int> finish(WidgetTester tester) async {
    var ms = 0;
    for (; lineOf(tester) != null && ms < 5000; ms += 20) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    return ms;
  }

  testWidgets('without a place the line runs out at once', (tester) async {
    size(tester, phone);
    await show(tester, ready: true);
    await tester.pump();
    final line = await land(tester);
    expect(line[1], foot[1]);
    expect((line[1] - line[0]).distance, lessThan(5));
    expect(await finish(tester), lessThan(600));
  });

  testWidgets('a paper without room for its picture does not hold the logo', (tester) async {
    size(tester, const Size(412, 560));
    await show(tester, ready: true, page: const Paper(child: SizedBox()));
    expect(await finish(tester), lessThan(1050));
  });

  testWidgets('if a place may still come, the logo waits a moment for it, but not longer', (tester) async {
    size(tester, phone);
    await show(tester, ready: true, page: const Paper(showArt: null, child: SizedBox()));
    for (var ms = 0; ms < 1480; ms += 20) {
      expect(lineOf(tester), foot);
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(await finish(tester), lessThan(1050));
  });

  testWidgets('a busy app does not use up the patience', (tester) async {
    size(tester, phone);
    await show(tester, ready: true, page: const Paper(showArt: null, child: SizedBox()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3)); // it hangs, and only then the chat is there
    await show(tester, ready: true, page: const Paper(child: SizedBox()));
    await tester.pump();
    final line = await land(tester);
    expect(line[0].dy, lessThan(300));
    await finish(tester);
  });

  testWidgets('one long picture does not swallow the movement', (tester) async {
    size(tester, phone);
    await show(tester, ready: true, page: const Paper(child: SizedBox()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(lineOf(tester), isNotNull);
    expect(pictureOf(tester), 0, reason: 'the line is still on its way');
    expect(await finish(tester), lessThan(1050));
  });

  testWidgets('a tap works at once under the line', (tester) async {
    size(tester, phone);
    var taps = 0;
    await show(
      tester,
      ready: true,
      page: Scaffold(
        body: Center(
          child: TextButton(onPressed: () => taps++, child: const Text('Log in')),
        ),
      ),
    );
    await tester.tap(find.text('Log in'));
    expect(taps, 1);
    await tester.pumpAndSettle();
  });

  testWidgets('the page can change in the middle', (tester) async {
    size(tester, phone);
    await show(tester, ready: true, page: const Paper(child: SizedBox()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await show(tester, ready: true);
    await tester.pumpAndSettle();
    expect(lineOf(tester), null);
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), null);
  });

  testWidgets('later pages show their picture without waiting', (tester) async {
    size(tester, phone);
    await show(tester, ready: true);
    await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await show(tester, ready: true, page: const Paper(child: SizedBox()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(pictureOf(tester), greaterThan(0));
    await tester.pumpAndSettle();
  });

  testWidgets('with less movement there is no logo once the app is ready', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    size(tester, phone);
    await show(tester, ready: false);
    expect(lineOf(tester), foot);
    await show(tester, ready: true, page: const Paper(child: SizedBox()));
    expect(lineOf(tester), null);
    await tester.pump();
    expect(pictureOf(tester), 1);
  });

  test('the start picture of Android is the same logo', () {
    final xml = File('android/app/src/main/res/drawable/start_mark.xml').readAsStringSync();
    String path(List<Offset> points) => [
      for (final (i, p) in points.indexed)
        '${i == 0 ? 'M' : 'L'}${(p.dx + 144).toStringAsFixed(1)},${(p.dy + 144).toStringAsFixed(1)}',
    ].join(' ');
    expect(xml, contains('android:pathData="${path(StartPainter.stem)} Z"'));
    expect(xml, contains('android:valueTo="${path(StartPainter.foot)} Z"'));
    expect(xml, contains('M${144 - StartPainter.radius},144 a'));
    final styles = File('android/app/src/main/res/values/styles.xml').readAsStringSync();
    expect(styles, contains('windowSplashScreenAnimatedIcon'));
  });
}
