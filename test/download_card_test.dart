import 'package:linemark/Providers/phone_ai.dart';
import 'package:linemark/Widgets/download_card.dart';
import 'package:linemark/Widgets/glyphs.dart';
import 'package:linemark/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  late FakePhoneAi ai;
  setUp(() => ai = FakePhoneAi()..installed.clear());

  Future<void> show(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: DownloadCard(ai: ai, models: () => PhoneModel.values, reason: 'Needs an AI.'),
      ),
    ),
  );

  InkPagePainter page(WidgetTester tester) =>
      tester
              .widget<CustomPaint>(
                find.byWidgetPredicate((w) => w is CustomPaint && w.painter is InkPagePainter),
              )
              .painter!
          as InkPagePainter;

  /// Changes the download and looks at the ink in each picture after it.
  Future<List<double>> levels(WidgetTester tester, void Function() how) async {
    ai.change(how);
    final seen = <double>[];
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      seen.add(page(tester).level);
    }
    return seen;
  }

  void ready() {
    ai.installed.addAll(PhoneModel.values);
    ai.progress = null;
  }

  testWidgets('the page fills as far as the download is', (tester) async {
    await show(tester);
    expect(page(tester).level, 0);
    await levels(tester, () => ai.progress = .25);
    expect(page(tester).level, closeTo(.225, .001));
    final way = await levels(tester, () => ai.progress = .6);
    expect(way, [...way]..sort(), reason: 'it never goes back');
    expect(way.first, lessThan(.4));
    expect(way.last, closeTo(.54, .001));
    expect(find.text('Downloading the AI: 60%'), findsOneWidget);
  });

  testWidgets('at the end a check, then the card closes', (tester) async {
    ai.progress = 1;
    await show(tester);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Checking the download...'), findsOneWidget);
    expect(page(tester).level, closeTo(.9, .001));
    expect((await levels(tester, ready)).last, 1);
    expect(find.text('The AI is ready'), findsOneWidget);
    expect(icon(Glyph.check), findsOneWidget);
    expect(find.byType(ButtonStyleButton), findsNothing);
    await tester.pump(const Duration(milliseconds: 1000));
    await tester.pumpAndSettle();
    expect(find.text('The AI is ready'), findsNothing);
    expect(tester.getSize(find.byType(DownloadCard)).height, 0);
  });

  for (final (name, problem) in [('cancelled', null), ('broken', 'The download stopped.')]) {
    testWidgets('a $name download drains, without a check', (tester) async {
      ai.progress = .99;
      await show(tester);
      await tester.pump(const Duration(milliseconds: 500));
      final way = await levels(tester, () {
        ai.progress = null;
        ai.problem = problem;
      });
      expect(way.first, greaterThan(.5));
      expect(way.last, 0);
      expect(icon(Glyph.check), findsNothing);
      expect(find.textContaining('One download of'), findsOneWidget);
      await tester.pumpAndSettle();
    });
  }

  for (final (name, problem) in [('cancelled', null), ('broken', 'The download stopped.')]) {
    testWidgets('no check if the download is $name after the file of this card', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(body: DownloadCard.toRead(ai)),
        ),
      );
      ai.change(() => ai.progress = .1);
      ai.change(() {
        ai.installed.add(PhoneModel.search);
        ai.progress = .3;
      });
      await tester.pump();
      ai.change(() {
        ai.progress = null;
        ai.problem = problem;
      });
      await tester.pump();
      expect(find.text('The AI is ready'), findsNothing);
      await tester.pumpAndSettle();
      expect(icon(Glyph.check), findsNothing);
    });
  }

  testWidgets('an AI that was already there shows nothing', (tester) async {
    ai.installed.addAll(PhoneModel.values);
    ai.known = false;
    await show(tester);
    ai.change(() => ai.known = true);
    await tester.pumpAndSettle();
    expect(find.text('The AI is ready'), findsNothing);
    expect(tester.getSize(find.byType(DownloadCard)).height, 0);
  });

  testWidgets('the card can go away while it says that the AI is ready', (tester) async {
    ai.progress = 1;
    await show(tester);
    ai.change(ready);
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    ai.change(() {});
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), null);
  });

  testWidgets('the wave moves only during the download', (tester) async {
    await show(tester);
    expect(tester.hasRunningAnimations, false);
    ai.change(() => ai.progress = .5);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 16));
    final before = page(tester).wave.value;
    await tester.pump(const Duration(milliseconds: 100));
    expect(page(tester).wave.value, isNot(before));
    ai.change(() => ai.progress = null);
    await tester.pumpAndSettle();
  });

  testWidgets('with less movement the ink stands still at the right place', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await show(tester);
    ai.change(() => ai.progress = .5);
    await tester.pump();
    await tester.pump();
    expect(page(tester).level, closeTo(.45, .001));
    expect(tester.hasRunningAnimations, false);
  });
}
