import 'dart:convert';
import 'dart:io';

import 'package:linemark/Pages/chat_screen.dart';
import 'package:linemark/Pages/documents_screen.dart';
import 'package:linemark/Pages/login_screen.dart';
import 'package:linemark/Widgets/chat_drawer.dart';
import 'package:linemark/Widgets/message_bubble.dart';
import 'package:linemark/main.dart' as app;
import 'package:linemark/words.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// Whether to wait at every screen, so that adb can take a picture.
const _pictures = bool.fromEnvironment('PICTURES');
var testFailed = true;

/// The real app on a phone, from the sign-up to the end of the account, against a local Firebase with the real rules and our real
/// function. Only the online AI is a stand-in. docs/PERFORMANCE.md says how to run it.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  tearDownAll(() => debugPrint('TEST ${testFailed ? 'failed' : 'passed'}'));

  testWidgets('sign up, ask, rename, change the language, delete, sign out, delete the account', (
    tester,
  ) async {
    Future<void> until(Finder what, {int seconds = 30}) async {
      final end = DateTime.now().add(Duration(seconds: seconds));
      while (what.evaluate().isEmpty) {
        if (DateTime.now().isAfter(end)) {
          final shown = tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).nonNulls.toList();
          fail('$what did not come. On the screen: $shown');
        }
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pump(const Duration(milliseconds: 600)); // the end of the movement
    }

    Future<void> tap(Finder what) async {
      await until(what);
      await tester.ensureVisible(what.first);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(what.first);
      await tester.pump(const Duration(milliseconds: 600));
    }

    // The local Firebase keeps the emails that the real one would send.
    Future<void> openVerificationLink(String email) async {
      final http = HttpClient();
      Future<String> get(Uri uri) async =>
          (await (await http.getUrl(uri)).close()).transform(utf8.decoder).join();
      final auth = Uri.parse('http://127.0.0.1:9099');
      final sent = jsonDecode(await get(auth.resolve('/emulator/v1/projects/demo-aia/oobCodes'))) as Map;
      final mail = (sent['oobCodes'] as List).lastWhere((m) => (m as Map)['email'] == email) as Map;
      final link = Uri.parse(mail['oobLink'] as String);
      await get(link.replace(host: auth.host, port: auth.port));
      http.close();
    }

    /// Tells the computer which screen this is, and waits for its picture.
    Future<void> picture(String name) async {
      debugPrint('TEST screen $name');
      if (_pictures) await tester.pump(const Duration(seconds: 2));
    }

    app.main();
    final words = english;
    await until(find.byType(LoginScreen));
    await picture('login');

    await tap(find.text(words.amNew));
    final email = 'test-${DateTime.now().millisecondsSinceEpoch}@example.com';
    await tester.enterText(find.widgetWithText(TextFormField, words.email), email);
    await tester.enterText(find.widgetWithText(TextFormField, words.password), 'only-for-this-test-1');
    await tester.enterText(find.widgetWithText(TextFormField, words.passwordAgain), 'only-for-this-test-1');
    FocusManager.instance.primaryFocus?.unfocus(); // the keyboard covers the button
    await tester.pump(const Duration(seconds: 1));
    await tap(find.widgetWithText(FilledButton, words.createAccount));

    await until(find.text(words.checkEmail));
    await picture('email');
    await openVerificationLink(email);
    await until(find.byType(ChatScreen));
    await picture('empty');

    // The free online model, because the AI of the phone is a large download.
    await tap(find.byTooltip(words.chooseModel));
    await picture('models');
    await tap(find.text('OpenRouter'));
    await until(find.byTooltip(words.send));
    await tester.enterText(find.byType(TextField), 'Hello, how are you?');
    await tap(find.byTooltip(words.send));
    await until(find.byTooltip(words.copy));
    expect(
      find.byType(MessageBubble),
      findsWidgets,
    ); // only an answer can be copied; a low screen shows just that
    expect(find.text(words.tryAgain), findsNothing); // an answer that broke off can be copied too
    await picture('answer');

    // A wide screen always shows the menu. On a low one the chats are further down.
    Future<void> openMenu() async {
      final button = find.byTooltip('Open navigation menu');
      if (button.evaluate().isNotEmpty) await tap(button);
      await until(find.byType(ChatDrawer));
    }

    final list = find.descendant(of: find.byType(ChatDrawer), matching: find.byType(Scrollable)).first;
    Future<void> scrollTo(Finder what, double by) async {
      for (var i = 0; i < 10 && what.hitTestable().evaluate().isEmpty; i++) {
        await tester.drag(list, Offset(0, by));
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    await openMenu();
    await picture('menu-first');
    await scrollTo(find.byTooltip(words.chatOptions), -80);
    await tap(find.byTooltip(words.chatOptions));
    await tap(find.text(words.rename));
    await tester.enterText(find.byType(TextField).last, 'My first chat');
    await tap(find.text(words.save));
    await until(find.text('My first chat'));
    await picture('menu');

    // Firestore shows a change before the server agrees. So ask the server what it has.
    final db = FirebaseFirestore.instance;
    await db.waitForPendingWrites();
    final chats = await db
        .collection('users')
        .doc(FirebaseAuth.instance.currentUser!.uid)
        .collection('chats')
        .get(const GetOptions(source: Source.server));
    expect(chats.docs.single.data()['chatTitle'], 'My first chat');
    final messages = await chats.docs.single.reference
        .collection('messages')
        .get(const GetOptions(source: Source.server));
    expect([for (final m in messages.docs) m.data()['isSentByMe']], unorderedEquals([true, false]));
    for (final m in messages.docs) {
      expect(m.data()['message'], 'Hello, how are you?'); // the stand-in repeats the question
      expect(m.data()['status'], 'complete');
    }

    await scrollTo(find.text('العربية'), 80);
    await tap(find.text('العربية'));
    await until(find.text(arabic.documents));
    expect(Directionality.of(tester.element(find.text(arabic.documents))), TextDirection.rtl);
    await picture('arabic');
    await tap(find.text('English'));
    await until(find.text(words.documents));

    await tap(find.text(words.documents));
    await until(find.byType(DocumentsScreen));
    await until(find.textContaining('To read documents')); // it offers the download of the AI first
    await picture('documents');
    await tester.pageBack();
    await tester.pump(const Duration(seconds: 1));

    if (find.byType(ChatDrawer).evaluate().isEmpty) await openMenu();
    await scrollTo(find.byTooltip(words.chatOptions), -80);
    await tap(find.byTooltip(words.chatOptions));
    await tap(find.text(words.delete));
    await tap(find.widgetWithText(TextButton, words.delete));
    await until(find.text(words.noChats));

    await tap(find.text(words.signOut));
    await until(find.byType(LoginScreen));

    Future<void> logIn() async {
      await tester.enterText(find.widgetWithText(TextFormField, words.email), email);
      await tester.enterText(find.widgetWithText(TextFormField, words.password), 'only-for-this-test-1');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump(const Duration(seconds: 1));
      await tap(find.widgetWithText(FilledButton, words.logIn));
    }

    await logIn();
    await until(find.byType(ChatScreen));
    await openMenu();
    await tap(find.byTooltip(words.accountOptions));
    await picture('account');
    await tap(find.text(words.deleteAccount));
    await tap(find.widgetWithText(TextButton, words.delete));
    await until(find.byType(LoginScreen));
    await logIn();
    await until(find.byType(SnackBar)); // this account does not exist any more
    expect(find.byType(LoginScreen), findsOneWidget);
    testFailed = false;
  });
}
