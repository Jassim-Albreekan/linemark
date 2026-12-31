import 'dart:async';
import 'dart:ui' as ui;

import 'package:linemark/Pages/chat_screen.dart';
import 'package:linemark/Providers/chat_controller.dart';
import 'package:linemark/Widgets/chat_drawer.dart';
import 'package:linemark/Widgets/download_card.dart';
import 'package:linemark/Widgets/glyphs.dart';
import 'package:linemark/Widgets/ink_drop.dart';
import 'package:linemark/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

/// Yellow means marked: what is chosen, what works now, and what was just touched.
void main() {
  final colors = buildTheme(Brightness.dark).colorScheme;

  testWidgets('the ink of the download is yellow, with a paler wave behind', (tester) async {
    late List<Color> middle;
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      InkPagePainter(
        level: .5,
        wave: const AlwaysStoppedAnimation(0),
        colors: colors,
      ).paint(Canvas(recorder), const Size(60, 76));
      final image = await recorder.endRecording().toImage(60, 76);
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!;
      // One column at the left edge, where there are no lines, from the top to the bottom.
      middle = [
        for (var y = 0; y < 76; y++)
          for (final at in [(y * 60 + 5) * 4])
            Color.fromARGB(
              bytes.getUint8(at + 3),
              bytes.getUint8(at),
              bytes.getUint8(at + 1),
              bytes.getUint8(at + 2),
            ),
      ];
    });
    expect(middle[60], colors.marker);
    expect(middle[10], colors.primaryContainer);
    final between = middle.toSet().difference({colors.marker, colors.primaryContainer});
    final paler = Color.lerp(colors.primaryContainer, colors.marker, .4)!;
    expect(between.any((c) => (c.r - paler.r).abs() < .03 && (c.g - paler.g).abs() < .03), true);
  });

  group('in the chat', () {
    late FakeWorld world;
    late ChatController chat;

    setUp(() => world = FakeWorld());

    Future<void> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      chat = world.controller();
      addTearDown(world.dispose);
      addTearDown(chat.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: ChatScreen(
            chat: chat,
            documents: world.documents,
            voice: FakeVoice(),
            openLink: (_) async => true,
            onSignOut: () {},
            onDeleteAccount: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('the send button is yellow when there is something to send, and while an answer is written, '
        'and the drop from it dries green', (tester) async {
      await open(tester);
      Color? button() => tester
          .widget<Material>(find.ancestor(of: icon(Glyph.send), matching: find.byType(Material)).first)
          .color;
      expect(button(), isNot(colors.marker));
      await tester.enterText(find.byType(TextField), 'How many days?');
      await tester.pumpAndSettle();
      expect(button(), colors.marker);
      world.phone.hold = Completer();
      await tester.tap(find.byTooltip('Send'));
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
        await tester.pump(const Duration(milliseconds: 16));
      }
      final drop = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((p) => p.painter)
          .whereType<DropPainter>();
      expect(drop.single.color, colors.marker);
      expect(button(), colors.marker);
      expect(tester.widget<InkDrop>(find.byType(InkDrop)).decoration.color, colors.primaryContainer);
      await tester.tap(find.byTooltip('Stop the answer'));
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
    });

    testWidgets('the open chat has a marker stroke at its edge', (tester) async {
      await world.addChat('a', 'Safety');
      await world.addChat('b', 'Holidays');
      await open(tester);
      chat.openChat('b');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      double stroke(String title) =>
          (tester
                      .widget<CustomPaint>(
                        find.ancestor(
                          of: find.descendant(of: find.byType(ChatDrawer), matching: find.text(title)),
                          matching: find.byWidgetPredicate(
                            (w) => w is CustomPaint && w.foregroundPainter is EdgeMark,
                          ),
                        ),
                      )
                      .foregroundPainter!
                  as EdgeMark)
              .long;
      expect((stroke('Holidays'), stroke('Safety')), (1, 0));
      chat.openChat('a');
      await tester.pumpAndSettle();
      expect((stroke('Holidays'), stroke('Safety')), (0, 1));
    });
  });

  for (final b in Brightness.values) {
    test('chosen, selected and working things are marked in the ${b.name} theme', () {
      final theme = buildTheme(b);
      final c = theme.colorScheme;
      const chosen = {WidgetState.selected};
      expect(theme.checkboxTheme.fillColor!.resolve(chosen), c.marker);
      expect(theme.checkboxTheme.checkColor!.resolve(chosen), c.onMarker);
      expect(theme.checkboxTheme.fillColor!.resolve({}), isNot(c.marker));
      expect(theme.textSelectionTheme.selectionColor!.withValues(alpha: 1), c.marker);
      expect(theme.textSelectionTheme.cursorColor, c.accent);
      expect(theme.progressIndicatorTheme.color, c.accent);
      expect(theme.chipTheme.checkmarkColor, c.accent);
      expect(c.accent, b == Brightness.dark ? c.marker : c.primary);
      expect(buildTheme(b), theme, reason: 'or the whole app fades over');
    });
  }
}
