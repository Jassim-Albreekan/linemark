import 'package:linemark/Widgets/animated_rows.dart';
import 'package:linemark/Widgets/movement.dart';
import 'package:linemark/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// How much of [f] can be seen, through all fades around it.
double opacityOf(WidgetTester tester, Finder f) => tester
    .widgetList<FadeTransition>(find.ancestor(of: f, matching: find.byType(FadeTransition)))
    .fold(1, (all, fade) => all * fade.opacity.value);

void main() {
  const step = Duration(milliseconds: 100);

  Future<void> show(WidgetTester tester, Widget child, {bool still = false}) => tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: Scaffold(body: child),
        ),
      ),
    ),
  );

  group('Appear', () {
    testWidgets('fades in and rises to its place', (tester) async {
      await show(
        tester,
        const Align(
          alignment: Alignment.topLeft,
          child: Appear(child: Text('a')),
        ),
      );
      expect(opacityOf(tester, find.text('a')), 0);
      expect(tester.getTopLeft(find.text('a')).dy, 16);
      await tester.pumpAndSettle();
      expect(opacityOf(tester, find.text('a')), 1);
      expect(tester.getTopLeft(find.text('a')).dy, 0);
    });

    testWidgets('a later order comes later', (tester) async {
      await show(
        tester,
        const Column(
          children: [
            Appear(child: Text('a')),
            Appear(order: 3, child: Text('b')),
          ],
        ),
      );
      await tester.pump(step);
      expect(opacityOf(tester, find.text('a')), greaterThan(0));
      expect(opacityOf(tester, find.text('b')), 0);
      await tester.pumpAndSettle();
      expect(opacityOf(tester, find.text('b')), 1);
    });

    testWidgets('grow makes room little by little', (tester) async {
      Widget page(bool more) => Column(
        children: [
          if (more) const Appear(key: ValueKey(1), grow: true, child: SizedBox(height: 100)),
          const Text('below', key: ValueKey(2)),
        ],
      );
      await show(tester, page(false));
      await show(tester, page(true));
      expect(tester.getTopLeft(find.text('below')).dy, 0);
      await tester.pump(step);
      expect(tester.getTopLeft(find.text('below')).dy, inExclusiveRange(0, 100));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('below')).dy, 100);
    });

    for (final (name, still, animate) in [('less movement', true, true), ('old content', false, false)]) {
      testWidgets('$name is there in the first frame', (tester) async {
        await show(
          tester,
          Appear(order: 5, animate: animate, child: const Text('a')),
          still: still,
        );
        expect(opacityOf(tester, find.text('a')), 1);
        expect(tester.getTopLeft(find.text('a')).dy, 0);
        expect(tester.hasRunningAnimations, false);
      });
    }
  });

  testWidgets('Swap changes only for another key', (tester) async {
    Widget text(String s, int key) => Swap(child: Text(s, key: ValueKey(key)));
    await show(tester, text('a', 1));
    await show(tester, text('b', 1));
    expect(tester.hasRunningAnimations, false);
    expect(find.text('a'), findsNothing);
    await show(tester, text('c', 2));
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('b'), findsOneWidget);
    expect(find.text('c'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('b'), findsNothing);
  });

  testWidgets('Swap leaves the old one as it is while it fades', (tester) async {
    Widget list(String name) => Swap(
      child: ListView(
        key: ValueKey(name),
        children: [for (var i = 0; i < 60; i++) SizedBox(height: 50, child: Text('$name $i'))],
      ),
    );
    await show(tester, list('old'));
    await tester.drag(find.byType(ListView), const Offset(0, -1000));
    await tester.pumpAndSettle();
    final line = find.text('old 25'), place = tester.getTopLeft(line).dy;
    await show(tester, list('new'));
    await tester.pump(const Duration(milliseconds: 40));
    expect(find.text('new 0'), findsOneWidget);
    expect(tester.getTopLeft(line).dy, place);
    await tester.pumpAndSettle();
    expect(line, findsNothing);
  });

  testWidgets('Shake moves, and ends where it was', (tester) async {
    Widget page(int times) => Align(
      alignment: Alignment.topLeft,
      child: Shake(times: times, child: const Text('a')),
    );
    await show(tester, page(0));
    expect(tester.hasRunningAnimations, false);
    await show(tester, page(1));
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.getTopLeft(find.text('a')).dx, isNot(0));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('a')).dx, 0);
  });

  testWidgets('Flash ends by itself, also after a second one, and leaves nothing behind', (tester) async {
    await show(tester, const _Flashing());
    final state = tester.state<_FlashingState>(find.byType(_Flashing));
    state.flash();
    await tester.pump(const Duration(seconds: 1));
    state.flash();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('true'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('false'), findsOneWidget);
    state.flash();
    await show(tester, const SizedBox()); // a timer that is left fails the test
  });

  group('AnimatedRows', () {
    final taps = <String>[];
    setUp(taps.clear);

    Future<void> rows(WidgetTester tester, List<String> items, {bool still = false}) => show(
      tester,
      CustomScrollView(
        slivers: [
          AnimatedRows<String>(
            items: items,
            idOf: (s) => s,
            row: (_, s) => ListTile(
              title: CrossedOut(child: Text(s)),
              onTap: () => taps.add(s),
            ),
            empty: const SliverToBoxAdapter(child: Text('nothing')),
          ),
        ],
      ),
      still: still,
    );

    testWidgets('a deleted row is crossed out, then closes, and takes no taps', (tester) async {
      await rows(tester, ['a', 'b', 'c']);
      expect(tester.hasRunningAnimations, false);
      final place = tester.getTopLeft(find.text('b')).dy;
      await rows(tester, ['a', 'c']);
      await tester.pump(step * 2); // the dialog closes first
      expect(find.text('b'), findsOneWidget);
      expect(tester.getTopLeft(find.text('b')).dy, place);
      final line = find.descendant(
        of: find.widgetWithText(ListTile, 'b'),
        matching: find.byType(CustomPaint),
      );
      expect(line, paints..line());
      await tester.tap(find.text('b'), warnIfMissed: false);
      expect(taps, isEmpty);
      await tester.pumpAndSettle();
      expect(find.text('b'), findsNothing);
      expect(tester.getTopLeft(find.text('c')).dy, place);
    });

    testWidgets('two deletes, one right after the other', (tester) async {
      await rows(tester, ['a', 'b', 'c']);
      await rows(tester, ['a', 'c']);
      await tester.pump(step);
      await rows(tester, ['a']);
      await tester.pump(step);
      expect(find.byType(ListTile), findsNWidgets(3));
      await tester.pumpAndSettle();
      expect(find.byType(ListTile), findsOneWidget);
    });

    testWidgets('a new row opens at its place', (tester) async {
      await rows(tester, ['b']);
      final place = tester.getTopLeft(find.text('b')).dy;
      await rows(tester, ['a', 'b']);
      expect(tester.getTopLeft(find.text('b')).dy, place);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('a')).dy, place);
      expect(tester.getTopLeft(find.text('b')).dy, greaterThan(place));
    });

    testWidgets('a delete that failed brings the row back', (tester) async {
      await rows(tester, ['a', 'b']);
      await rows(tester, ['b']);
      await tester.pump(step);
      await rows(tester, ['a', 'b']);
      await tester.pumpAndSettle();
      expect(find.byType(ListTile), findsNWidgets(2));
      expect(opacityOf(tester, find.text('a')), 1);
      await tester.tap(find.text('a'));
      expect(taps, ['a']);
    });

    testWidgets('a row that falls out because of a new one is not crossed out', (tester) async {
      await rows(tester, ['b', 'c']);
      await rows(tester, ['a', 'b']);
      await tester.pump(step);
      expect(find.text('c'), findsNothing);
    });

    testWidgets('many rows at once, and another order, are simply there', (tester) async {
      await rows(tester, ['a', 'b']);
      await rows(tester, ['b', 'a', for (var i = 0; i < 5; i++) '$i']);
      expect(tester.hasRunningAnimations, false);
      expect(tester.getTopLeft(find.text('b')).dy, lessThan(tester.getTopLeft(find.text('a')).dy));
    });

    testWidgets('a row deleted out of view is gone when one scrolls there', (tester) async {
      final all = [for (var i = 0; i < 60; i++) '$i'];
      await rows(tester, all);
      await rows(tester, all.sublist(0, 59));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('58'), 500);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -500));
      await tester.pump();
      expect(find.text('59'), findsNothing);
    });

    testWidgets('a row that is scrolled away while it leaves does not leave again', (tester) async {
      final all = [for (var i = 0; i < 60; i++) '$i'];
      await rows(tester, all);
      await rows(tester, all.sublist(1));
      await tester.pump(step);
      final scroll = tester.state<ScrollableState>(find.byType(Scrollable)).position;
      scroll.jumpTo(2000);
      await tester.pumpAndSettle();
      scroll.jumpTo(0);
      await tester.pump();
      expect(find.text('0'), findsNothing);
      expect(tester.hasRunningAnimations, false);
    });

    testWidgets('a change taken back before the first picture', (tester) async {
      await rows(tester, ['a', 'b']);
      await rows(tester, ['b']);
      await rows(tester, ['a', 'b']);
      await tester.pumpAndSettle();
      expect(opacityOf(tester, find.text('a')), 1);
      await rows(tester, ['a', 'b', 'c']);
      await rows(tester, ['a', 'b']);
      await tester.pumpAndSettle();
      expect(find.byType(ListTile), findsNWidgets(2));
    });

    testWidgets('the text for an empty list waits for the last row', (tester) async {
      await rows(tester, ['a']);
      await rows(tester, []);
      await tester.pump(step);
      expect(find.text('nothing'), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('nothing'), findsOneWidget);
    });

    testWidgets('with less movement a row goes at once', (tester) async {
      await rows(tester, ['a', 'b'], still: true);
      await rows(tester, ['b'], still: true);
      await tester.pump();
      expect(find.text('a'), findsNothing);
    });
  });
}

class _Flashing extends StatefulWidget {
  const _Flashing();
  @override
  State<_Flashing> createState() => _FlashingState();
}

class _FlashingState extends State<_Flashing> with Flash {
  @override
  Widget build(BuildContext context) => Text('$flashing');
}
