import 'package:linemark/Pages/login_screen.dart';
import 'package:linemark/Providers/voice.dart';
import 'package:linemark/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  /// There is no Firebase here, so a tap that reaches the sign-in shows this message.
  const reached = 'Something went wrong. Try again.';

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.pumpAndSettle();
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  for (final size in const [Size(360, 640), Size(360, 800), Size(412, 915), Size(800, 1280)]) {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('login and sign-up work on ${size.width}x${size.height}, text x$scale', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: const LoginScreen()));

        await tap(tester, 'Log in');
        expect(find.text('Please enter a password'), findsOneWidget);
        await tester.enterText(find.byKey(const ValueKey('email')), 'a@example.com');
        await tester.enterText(find.byKey(const ValueKey('password')), 'secret-1');
        await tap(tester, 'Log in');
        expect(find.text(reached), findsOneWidget);
        await tester.pump(const Duration(seconds: 5)); // the message goes away
        await tester.pumpAndSettle();

        await tester.enterText(find.byKey(const ValueKey('password')), '');
        await tap(tester, 'Log in');
        expect(find.text('Please enter a password'), findsOneWidget);
        await tap(tester, 'I am new here, create an account');
        expect(find.text('Please enter a password'), findsNothing); // a new form starts without errors
        expect(find.text('a@example.com'), findsOneWidget); // and keeps what you typed
        await tester.enterText(find.byKey(const ValueKey('password')), 'secret-1');
        await tap(tester, 'Create account');
        expect(find.text('Please confirm your password'), findsOneWidget);
        await tester.enterText(find.byKey(const ValueKey('password2')), 'secret-1');
        await tap(tester, 'Create account');
        expect(find.text(reached), findsOneWidget);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      });
    }
  }

  testWidgets('no Facebook button without an own Facebook app', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: const LoginScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Continue with Facebook'), findsNothing);
  });

  for (final (code, message) in [('FAILED', 'No connection'), ('CANCELLED', null)]) {
    testWidgets('a Facebook sign-in that ends with $code', (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('app.meedu/flutter_facebook_auth'),
        (_) async => throw PlatformException(code: code, message: 'No connection'),
      );
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: const LoginScreen(withFacebook: true)));
      final button = find.text('Continue with Facebook');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), message == null ? findsNothing : findsOneWidget);
      if (message != null) expect(find.text(message), findsOneWidget);
      expect(find.text('Log in'), findsOneWidget, reason: 'the button is ready again');
    });
  }

  testWidgets('the microphone still works after signing in again', (tester) async {
    const speech = MethodChannel('plugin.csdcorp.com/speech_to_text');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(speech, (call) async => call.method == 'locales' ? <String>[] : true);
    messenger.setMockMethodCallHandler(const MethodChannel('flutter_tts'), (_) async => 1);
    Future<void> status(String value) => messenger.handlePlatformMessage(
      speech.name,
      speech.codec.encodeMethodCall(MethodCall('notifyStatus', value)),
      (_) {},
    );

    final first = Voice();
    await first.listen(onWords: (_, _) {});
    await status('listening');
    expect(first.listening, true);
    first.dispose();
    await tester.pump(const Duration(seconds: 1));

    final second = Voice();
    await second.listen(onWords: (_, _) {});
    await status('listening');
    expect(second.listening, true);
    second.dispose();
    await tester.pump(const Duration(seconds: 1));
  });
}
