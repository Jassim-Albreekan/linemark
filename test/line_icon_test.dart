import 'package:linemark/Widgets/glyphs.dart';
import 'package:linemark/Widgets/line_icon.dart';
import 'package:linemark/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  GlyphPainter painter(WidgetTester tester) =>
      tester
              .widget<CustomPaint>(
                find.descendant(of: find.byType(LineIcon), matching: find.byType(CustomPaint)),
              )
              .painter!
          as GlyphPainter;
  double at(WidgetTester tester) => painter(tester).time.value;

  Future<void> show(WidgetTester tester, Widget child, {bool still = false}) => tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(),
      builder: (context, page) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: still),
        child: page!,
      ),
      home: Scaffold(body: child),
    ),
  );

  Widget button({VoidCallback? onPressed, bool active = false}) => Center(
    child: Pressing(
      enabled: onPressed != null,
      child: IconButton(
        onPressed: onPressed,
        icon: LineIcon(Glyph.copy, active: active),
      ),
    ),
  );

  testWidgets('an icon changes over in 380 ms and back in 260 ms', (tester) async {
    await show(tester, const LineIcon(Glyph.copy));
    expect(at(tester), 0);
    await show(tester, const LineIcon(Glyph.copy, active: true));
    await tester.pump(const Duration(milliseconds: 190));
    expect(at(tester), inExclusiveRange(.2, .8));
    await tester.pump(const Duration(milliseconds: 191));
    expect(at(tester), 1);
    await show(tester, const LineIcon(Glyph.copy));
    await tester.pump(const Duration(milliseconds: 130));
    expect(at(tester), inExclusiveRange(.2, .8));
    await tester.pump(const Duration(milliseconds: 131));
    expect(at(tester), 0);
    expect(tester.hasRunningAnimations, false);
  });

  testWidgets('an icon that is on from the start is simply there', (tester) async {
    await show(tester, const LineIcon(Glyph.copy, active: true));
    expect(at(tester), 1);
    expect(tester.hasRunningAnimations, false);
  });

  testWidgets('a fresh icon plays when it comes', (tester) async {
    await show(tester, const LineIcon(Glyph.copy, active: true, fresh: true));
    expect(at(tester), 0);
    await tester.pumpAndSettle();
    expect(at(tester), 1);
  });

  testWidgets('a second change turns around in the middle', (tester) async {
    await show(tester, const LineIcon(Glyph.copy));
    await show(tester, const LineIcon(Glyph.copy, active: true));
    await tester.pump(const Duration(milliseconds: 200));
    final before = at(tester);
    await show(tester, const LineIcon(Glyph.copy));
    await tester.pump(const Duration(milliseconds: 8));
    expect(at(tester), closeTo(before, .1));
    await tester.pump(const Duration(milliseconds: 40));
    expect(at(tester), lessThan(before));
    await tester.pumpAndSettle();
    expect(at(tester), 0);
  });

  testWidgets('a short tap plays both shapes and rests again', (tester) async {
    var taps = 0;
    await show(tester, button(onPressed: () => taps++));
    await tester.tap(find.byType(IconButton));
    var most = 0.0;
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (at(tester) > most) most = at(tester);
    }
    expect((taps, most, at(tester)), (1, 1.0, 0.0));
    await tester.pumpAndSettle();
  });

  testWidgets('an icon stays on as long as the finger', (tester) async {
    await show(tester, button(onPressed: () {}));
    final finger = await tester.startGesture(tester.getCenter(find.byType(IconButton)));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(at(tester), 1);
    await finger.up();
    await tester.pumpAndSettle();
    expect(at(tester), 0);
  });

  testWidgets('an icon that a tap turns on stays on, and the next tap turns it off', (tester) async {
    var active = false;
    await show(
      tester,
      StatefulBuilder(
        builder: (_, setState) => button(active: active, onPressed: () => setState(() => active = !active)),
      ),
    );
    await tester.tap(find.byType(IconButton));
    await tester.pumpAndSettle();
    expect(at(tester), 1);
    await tester.tap(find.byType(IconButton));
    await tester.pumpAndSettle();
    expect(at(tester), 0);
  });

  testWidgets('a finger that scrolls does not play the icon', (tester) async {
    await show(
      tester,
      ListView(
        children: [
          button(onPressed: () {}),
          const SizedBox(height: 2000),
        ],
      ),
    );
    final finger = await tester.startGesture(tester.getCenter(find.byType(IconButton)));
    await tester.pump(const Duration(milliseconds: 16));
    await finger.moveBy(const Offset(0, -10));
    await finger.moveBy(const Offset(0, -20));
    await tester.pump();
    final then = at(tester);
    await tester.pump(const Duration(milliseconds: 60));
    expect(at(tester), lessThanOrEqualTo(then));
    await finger.up();
    await tester.pumpAndSettle();
    expect(at(tester), 0);
  });

  testWidgets('a button that is off does not play', (tester) async {
    await show(tester, button());
    await tester.tap(find.byType(IconButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(at(tester), 0);
    expect(painter(tester).ink.a, lessThan(.5));
  });

  testWidgets('with less movement the second shape is there at once, and a tap changes nothing', (
    tester,
  ) async {
    await show(tester, const LineIcon(Glyph.copy), still: true);
    await show(tester, const LineIcon(Glyph.copy, active: true), still: true);
    expect(at(tester), 1);
    await show(tester, button(onPressed: () {}), still: true);
    final finger = await tester.startGesture(tester.getCenter(find.byType(IconButton)));
    await tester.pump();
    expect(at(tester), 0);
    await finger.up();
    await tester.pumpAndSettle();
  });

  testWidgets('it can go away in the middle', (tester) async {
    await show(tester, button(onPressed: () {}));
    await tester.tap(find.byType(IconButton));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('the label is read aloud, and without one there is nothing', (tester) async {
    final semantics = tester.ensureSemantics();
    await show(tester, const LineIcon(Glyph.copy, label: 'Chosen'));
    expect(find.bySemanticsLabel('Chosen'), findsOneWidget);
    await show(tester, const LineIcon(Glyph.copy));
    expect(find.bySemanticsLabel(RegExp('.')), findsNothing);
    semantics.dispose();
  });
}
