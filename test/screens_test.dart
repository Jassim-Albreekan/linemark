import 'dart:async';
import 'dart:convert';

import 'package:linemark/Pages/chat_screen.dart';
import 'package:linemark/Pages/documents_screen.dart';
import 'package:linemark/Providers/api_exception.dart';
import 'package:linemark/Providers/assistant.dart';
import 'package:linemark/Providers/chat_controller.dart';
import 'package:linemark/Providers/chat_repository.dart';
import 'package:linemark/Providers/chats_model.dart';
import 'package:linemark/Providers/documents.dart';
import 'package:linemark/Providers/message_model.dart';
import 'package:linemark/Providers/phone_ai.dart';
import 'package:linemark/Widgets/chat_drawer.dart';
import 'package:linemark/Widgets/citation_sheet.dart';
import 'package:linemark/Widgets/document_picker_sheet.dart';
import 'package:linemark/Widgets/glyphs.dart';
import 'package:linemark/Widgets/message_bubble.dart';
import 'package:linemark/Widgets/model_sheet.dart';
import 'package:linemark/theme.dart';
import 'package:linemark/rag/answers.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mock_exceptions/mock_exceptions.dart';

import 'fakes.dart';

const question = 'How many days of annual leave?';

void main() {
  late FakeWorld world;
  late FakeVoice voice;
  late ChatController chat;
  var signedOut = false, deleted = false;
  var opened = <Uri>[];
  var canOpen = true;

  setUp(() {
    opened = [];
    canOpen = true;
    world = FakeWorld();
    voice = FakeVoice();
    signedOut = deleted = false;
  });

  /// A small phone with large text, where layout problems show first.
  Future<void> open(
    WidgetTester tester, {
    double textScale = 1.3,
    ChatRepository? repo,
    bool withDocument = true,
  }) async {
    if (withDocument) await world.addDocument('d1', 'HR policy.pdf', pages: 6, page: 4);
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    chat = repo == null
        ? world.controller()
        : ChatController(
            Assistant(chats: repo, documents: world.documents, phone: world.phone, cloud: world.cloud),
          );
    addTearDown(world.dispose);
    addTearDown(chat.dispose);
    await tester.pumpWidget(
      MaterialApp(
        restorationScopeId: 'app',
        theme: buildTheme(),
        home: ChatScreen(
          chat: chat,
          documents: world.documents,
          voice: voice,
          openLink: (uri) async {
            opened.add(uri);
            return canOpen;
          },
          onSignOut: () => signedOut = true,
          onDeleteAccount: () => deleted = true,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Some parts use real time (isolates, the HTTP client), the rest uses the clock of the test.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  Future<void> ask(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    await settle(tester);
  }

  Future<void> openDrawer(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
  }

  /// The tests of the bubbles only need an answer with these sources.
  void answerWith(String text, [Map<String, Object?>? citation]) => world.events = [
    ('token', {'text': text}),
    (
      'citations',
      {
        'items': [?citation],
      },
    ),
    ('done', {'status': 'complete'}),
  ];

  void choosePaid() => chat.chooseModel(chat.models.last);

  Finder inDrawer(Finder f) => find.descendant(of: find.byType(ChatDrawer), matching: f);

  Future<void> menu(WidgetTester tester, String title, String choice) async {
    await tester.tap(
      find.descendant(of: find.widgetWithText(ListTile, title), matching: find.byTooltip('Chat options')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(choice));
    await tester.pumpAndSettle();
  }

  testWidgets('empty state, first question, automatic title', (tester) async {
    await open(tester);
    expect(find.text('What do you want to find?'), findsOneWidget);
    await openDrawer(tester);
    expect(find.text('No chats yet'), findsOneWidget);
    await tester.tap(inDrawer(find.text('New chat')));
    await tester.pumpAndSettle();

    await ask(tester, 'How many days of annual leave?');
    expect(find.text('How many days of annual leave?'), findsOneWidget);
    expect(find.text('Annual leave is 21 days [1].'), findsOneWidget);
    expect(find.text('Annual leave days'), findsOneWidget, reason: 'the title in the top bar');
    expect(voice.spoken, isEmpty, reason: 'typed questions are not read aloud');
  });

  testWidgets('the menu beside sign out has the privacy page and deletes the account', (tester) async {
    await open(tester);
    Future<void> choose(String choice) async {
      await openDrawer(tester);
      await tester.tap(find.byTooltip('Account options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
    }

    await choose('Privacy');
    expect(opened.single.path, endsWith('PRIVACY.md'));
    await tester.tapAt(const Offset(790, 300)); // closes the drawer
    await tester.pumpAndSettle();
    await choose('Delete my account');
    expect((deleted, signedOut), (true, false));
  });

  testWidgets('switch, rename and delete from the drawer', (tester) async {
    await world.addChat('a', 'Safety rules');
    await world.addMessage('a', 'm1', 'Wear a helmet');
    await world.addChat('b', 'A very long chat title that can never fit on one line of a small phone');
    await open(tester);
    await openDrawer(tester);
    final row = tester.widget<ListTile>(
      find.ancestor(of: inDrawer(find.textContaining('A very long')), matching: find.byType(ListTile)),
    );
    expect(row.selected, true);
    await tester.tap(find.text('Safety rules'));
    await tester.pumpAndSettle();
    expect(find.text('Wear a helmet'), findsOneWidget);

    await openDrawer(tester);
    await menu(tester, 'Safety rules', 'Rename');
    final dialogText = find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));
    await tester.enterText(dialogText, '   ');
    await tester.pump();
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, 'Save')).onPressed, null);
    await tester.enterText(dialogText, 'قواعد السلامة');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(inDrawer(find.text('قواعد السلامة')), findsOneWidget);

    await menu(tester, 'قواعد السلامة', 'Delete');
    expect(find.text('Its messages will be deleted permanently. Your documents stay.'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect((await world.chats.doc('a').get()).exists, true);
    await menu(tester, 'قواعد السلامة', 'Delete');
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(inDrawer(find.text('قواعد السلامة')), findsNothing);
    expect(chat.chatId, 'b');
  });

  testWidgets('a failed delete explains itself', (tester) async {
    await world.addChat('a', 'Safety rules');
    await open(tester);
    await openDrawer(tester);
    whenCalling(
      Invocation.method(#delete, null),
    ).on(world.chats.doc('a')).thenThrow(FirebaseException(plugin: 'firestore', code: 'unavailable'));
    await menu(tester, 'Safety rules', 'Delete');
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text(ApiException.offline.message), findsOneWidget);
    expect(inDrawer(find.text('Safety rules')), findsOneWidget);
  });

  testWidgets('opening the drawer closes the keyboard', (tester) async {
    await open(tester);
    await tester.showKeyboard(find.byType(TextField));
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(350, 300));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('a long document list stays below the status bar', (tester) async {
    for (var i = 0; i < 20; i++) {
      await world.addDocument('d$i', 'file $i.pdf');
    }
    await open(tester);
    tester.view.padding = const FakeViewPadding(top: 50);
    await tester.tap(find.byTooltip('This chat uses all documents'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byType(BottomSheet)).dy, greaterThanOrEqualTo(50));
  });

  testWidgets('sign out', (tester) async {
    await open(tester);
    await openDrawer(tester);
    await tester.tap(find.text('Sign out'));
    expect(signedOut, true);
  });

  testWidgets('error and retry', (tester) async {
    await open(tester);
    world.phone.failWith = const ApiException('hourly_limit', 'Message for hourly_limit');
    await ask(tester, question);
    expect(find.text('Message for hourly_limit'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Annual leave is 21 days [1].'), findsOneWidget);
  });

  testWidgets('stop button while an answer is written', (tester) async {
    await open(tester);
    world.phone.hold = Completer();
    await tester.enterText(find.byType(TextField), question);
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Annual'), findsOneWidget);
    await tester.tap(find.byTooltip('Stop the answer'));
    await tester.pumpAndSettle();
    expect(find.text('Stopped'), findsOneWidget);
    expect(find.byTooltip('Send'), findsOneWidget);
  });

  testWidgets('Arabic is right-to-left and English left-to-right in one chat', (tester) async {
    await open(tester);
    choosePaid();
    answerWith('مدة الإجازة 21 يوماً.');
    await ask(tester, 'كم مدة الإجازة؟');
    TextDirection direction(String text) => Directionality.of(tester.element(find.text(text)));
    expect(direction('كم مدة الإجازة؟'), TextDirection.rtl);
    expect(direction('مدة الإجازة 21 يوماً.'), TextDirection.rtl);
    answerWith('It is 21 days.');
    await ask(tester, 'And in English?');
    expect(direction('It is 21 days.'), TextDirection.ltr);
  });

  testWidgets('copy and read aloud', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    await open(tester);
    await ask(tester, question);
    await tester.tap(find.byTooltip('Copy'));
    await tester.pumpAndSettle();
    expect(copied, 'Annual leave is 21 days [1].');
    expect(find.byTooltip('Copied'), findsOneWidget);
    await tester.tap(find.byTooltip('Read aloud'));
    expect(voice.spoken, ['Annual leave is 21 days [1].']);
  });

  testWidgets('the audio button stops the audio while it plays', (tester) async {
    await open(tester);
    await ask(tester, question);
    await ask(tester, question);
    expect(find.byTooltip('Read aloud'), findsNWidgets(2));
    await tester.tap(find.byTooltip('Read aloud').first);
    await tester.pump();
    expect(find.byTooltip('Read aloud'), findsOneWidget, reason: 'only the button of this answer changes');
    await tester.tap(find.byTooltip('Stop reading'));
    await tester.pump();
    expect(voice.speakingId, null);
    expect(voice.spoken.length, 1);
    expect(find.byTooltip('Read aloud'), findsNWidgets(2));
  });

  testWidgets('the audio stops when another chat is opened', (tester) async {
    await open(tester);
    await ask(tester, question);
    await tester.tap(find.byTooltip('Read aloud'));
    await tester.pump();
    expect(voice.speakingId, isNotNull);
    await tester.tap(find.byTooltip('New chat'));
    await tester.pumpAndSettle();
    expect(voice.speakingId, null);
  });

  testWidgets('a spoken question is not read aloud in another chat', (tester) async {
    await open(tester);
    final hold = world.phone.hold = Completer();
    await tester.tap(find.byTooltip('Speak'));
    voice.onWords!(question, true);
    await tester.pump();
    chat.newChat();
    hold.complete();
    await settle(tester);
    expect(chat.isBusy, false);
    expect(voice.spoken, isEmpty);
  });

  testWidgets('a spoken question shows the stop button at its answer', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Speak'));
    voice.onWords!(question, true);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Stop reading'), findsOneWidget);
  });

  testWidgets('a spoken question is sent and its answer is read aloud', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Speak'));
    voice.onWords!('how many', false);
    await tester.pump();
    expect(find.text('how many'), findsOneWidget);
    voice.onWords!('how many days of annual leave', true);
    await tester.pumpAndSettle();
    expect(find.text('how many days of annual leave'), findsOneWidget);
    expect(voice.spoken, ['Annual leave is 21 days [1].']);
  });

  testWidgets('a typed question is still there after Android closed the app', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'half a question');
    await tester.pump();
    await tester.restartAndRestore();
    expect(find.text('half a question'), findsOneWidget);
    await tester.tap(find.byTooltip('Send'));
    await settle(tester);
    await tester.restartAndRestore();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
  });

  testWidgets('an answer that comes while the app is away is not read aloud', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Speak'));
    await tester.pump();
    leave(tester);
    addTearDown(() => comeBack(tester));
    voice.onWords!(question, true);
    await settle(tester);
    expect(chat.messages!.last.message, contains('21 days'));
    expect(voice.spoken, isEmpty);
  });

  testWidgets('spoken words are added to a draft, and nothing arrives after sending', (tester) async {
    await open(tester);
    final box = find.byType(TextField).last;
    await tester.enterText(box, 'Annual leave:');
    await tester.tap(find.byTooltip('Speak'));
    voice.onWords!('how many days', false);
    await tester.pump();
    expect(find.text('Annual leave: how many days'), findsOneWidget);
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(voice.listening, false);
    voice.onWords!('how many days of', true);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(box).controller!.text, isEmpty);
    expect(world.phone.asked.where((a) => a.rules != titleRules), hasLength(1));
  });

  testWidgets('a spoken question is not sent to another chat', (tester) async {
    await world.addChat('a', 'Safety rules');
    await world.addChat('b', 'Prices');
    await open(tester);
    await tester.tap(find.byTooltip('Speak'));
    final onWords = voice.onWords!;
    await openDrawer(tester);
    await tester.tap(find.text('Safety rules'));
    await tester.pumpAndSettle();
    onWords('how much is it', true);
    await tester.pumpAndSettle();
    expect(world.phone.asked, isEmpty);
  });

  Future<void> scrollModels(WidgetTester tester, Finder to, [double by = 100]) async {
    final list = find.descendant(of: find.byType(ModelSheet), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(to, by, scrollable: list);
    await tester.pumpAndSettle();
  }

  testWidgets('the user sees which model is free, and can switch', (tester) async {
    await open(tester);
    await tester.tap(find.text('Gemma 4 Free'));
    await tester.pumpAndSettle();
    expect(find.text('Free'), findsNWidgets(2));
    expect(find.text('Runs on this phone, also without internet.'), findsOneWidget);
    expect(tester.widget<Text>(find.text('AI model')).style!.color, buildTheme().colorScheme.onSurface);
    // The letters of the tests are very wide, so the list is longer than on a phone.
    await scrollModels(tester, find.textContaining('are sent to OpenRouter'));
    await scrollModels(tester, find.text('Paid'));
    await scrollModels(tester, find.textContaining('are sent to OpenAI.'));
    await scrollModels(tester, find.text('OpenAI GPT-6.1 Terra'), -100);
    await tester.tap(find.text('OpenAI GPT-6.1 Terra'));
    await tester.pumpAndSettle();
    expect(find.text('OpenAI GPT-6.1 Terra Paid'), findsOneWidget);
    await ask(tester, question);
    expect(find.text('From OpenAI'), findsOneWidget);
  });

  testWidgets('the list shows the state of every model, and asks again each time', (tester) async {
    await open(tester, textScale: 1);
    await tester.tap(find.text('Gemma 4 Free'));
    await tester.pumpAndSettle();
    expect(find.text('Always available'), findsOneWidget);
    expect(find.text('Available: 42 free questions left today'), findsOneWidget);
    await scrollModels(tester, find.text('Recharge needed: no credit left'));
    await scrollModels(tester, find.text('OpenRouter'), -100);
    await tester.tap(find.text('OpenRouter'));
    await tester.pumpAndSettle();
    world.failWith = (404, '<html>');
    world.phone.installed.clear();
    await tester.tap(find.text('OpenRouter Free'));
    await tester.pumpAndSettle();
    expect(find.text('Needs one download of 3.0 GB'), findsOneWidget);
    expect(find.text('Not set up yet'), findsWidgets);
  });

  testWidgets('a phone with too little memory explains why the free model is off', (tester) async {
    world.phone.tooSmall = true;
    await open(tester);
    await tester.tap(find.text('OpenRouter Free'));
    await tester.pumpAndSettle();
    expect(find.text('This phone has too little memory for it.'), findsOneWidget);
    await tester.tap(find.text('Gemma 4'));
    await tester.pumpAndSettle();
    expect(chat.model.id, 'online');
  });

  testWidgets('the AI is offered, downloaded, cancelled and tried again', (tester) async {
    world.phone.installed.clear();
    await open(tester);
    expect(find.textContaining('One download of 3.0 GB'), findsOneWidget);
    await tester.tap(find.text('Download'));
    await tester.pump();
    expect(find.text('Downloading the AI: 25%'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    world.phone.change(() => world.phone.problem = 'The download stopped.');
    await tester.pump();
    expect(find.text('The download stopped.'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    world.phone.change(() => world.phone.installed.addAll(PhoneModel.values));
    await tester.pump();
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('citations open the exact passage', (tester) async {
    await open(tester);
    await ask(tester, question);
    await tester.tap(find.text('p. 4'));
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    expect(find.descendant(of: sheet, matching: find.text('HR policy.pdf')), findsOneWidget);
    expect(find.text('Page 4'), findsOneWidget);
    expect(find.textContaining('Unused days move', findRichText: true), findsOneWidget);
  });

  testWidgets('a citation without a page shows the section', (tester) async {
    await open(tester);
    choosePaid();
    answerWith('Yes [1].', {
      'number': 1,
      'chunkId': 'd1/0',
      'documentId': 'd1',
      'documentName': 'guide.docx',
      'heading': 'Travel costs',
      'quote': 'Employees get 21 days of annual leave.',
    });
    await ask(tester, question);
    await tester.tap(find.textContaining('guide.docx'));
    await tester.pumpAndSettle();
    expect(find.text('Travel costs'), findsOneWidget);
    expect(find.textContaining('Page'), findsNothing);
  });

  testWidgets('a citation of a deleted document still shows the quote', (tester) async {
    await open(tester);
    await ask(tester, question);
    await world.documents.delete('d1');
    await tester.pumpAndSettle();
    await tester.tap(find.text('p. 4'));
    await tester.pumpAndSettle();
    expect(find.textContaining('This document was deleted'), findsOneWidget);
    expect(find.textContaining('Employees get 21 days', findRichText: true), findsOneWidget);
  });

  group('web sources', () {
    const page = 'https://example.com/news?id=7';
    void useSource(String url) =>
        answerWith('Rates fell [1].', {'number': 1, 'documentName': 'Rates today', 'url': url});

    testWidgets('a web source opens the page, not a passage', (tester) async {
      useSource(page);
      await open(tester);
      choosePaid();
      await ask(tester, question);
      expect(icon(Glyph.web), findsOneWidget);
      expect(find.text('example.com'), findsOneWidget, reason: 'a page can give itself any title');
      await tester.tap(find.text('Rates today'));
      await tester.pumpAndSettle();
      expect(opened, [Uri.parse(page)]);
      expect(find.byType(CitationSheet), findsNothing);
    });

    testWidgets('the mark inside the answer opens it too', (tester) async {
      useSource(page);
      await open(tester);
      choosePaid();
      await ask(tester, question);
      final text = tester
          .state<EditableTextState>(
            find.descendant(of: find.byType(MessageBubble).first, matching: find.byType(EditableText)),
          )
          .renderEditable;
      final at = text.plainText.indexOf('[1]');
      final box = text.getBoxesForSelection(TextSelection(baseOffset: at, extentOffset: at + 3)).single;
      await tester.tapAt(text.localToGlobal(box.toRect().center));
      await tester.pumpAndSettle();
      expect(opened, [Uri.parse(page)]);
    });

    testWidgets('a page that cannot be opened shows a message', (tester) async {
      canOpen = false;
      useSource(page);
      await open(tester);
      choosePaid();
      await ask(tester, question);
      await tester.tap(find.text('Rates today'));
      await tester.pumpAndSettle();
      expect(find.text('This page could not be opened.'), findsOneWidget);
    });

    for (final url in ['javascript:alert(1)', 'file:///etc/hosts', 'https://', 'intent://x#Intent;end']) {
      testWidgets('$url is never opened', (tester) async {
        useSource(url);
        await open(tester);
        choosePaid();
        await ask(tester, question);
        expect(icon(Glyph.web), findsNothing);
        await tester.tap(find.text('Rates today'));
        await tester.pumpAndSettle();
        expect(opened, isEmpty);
      });
    }
  });

  testWidgets('without documents the answer offers an upload', (tester) async {
    await open(tester, withDocument: false);
    await ask(tester, question);
    await tester.tap(find.text('Add a document'));
    await tester.pumpAndSettle();
    expect(find.byType(DocumentsScreen), findsOneWidget);
  });

  testWidgets('a chosen document that was deleted does not block the chat', (tester) async {
    await world.addChat(
      'c',
      'Chat',
      more: {
        'documentIds': ['gone'],
      },
    );
    await open(tester);
    await ask(tester, question);
    expect(find.text('Add a document'), findsNothing);
    await tester.tap(find.text('Choose documents'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, 'All documents')).value,
      true,
    );
    await tester.tap(find.text('Use these documents'));
    await tester.pumpAndSettle();
    expect(chat.documentIds, isEmpty);
  });

  testWidgets('pick the documents of a chat', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('This chat uses all documents'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'HR policy.pdf'));
    await tester.pump();
    await tester.tap(find.text('Use these documents'));
    await tester.pumpAndSettle();
    expect(chat.documentIds, ['d1']);
  });

  group('upload from the document button', () {
    Future<void> openSheet(WidgetTester tester, String text, {List<String> selected = const []}) async {
      addTearDown(world.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: DocumentPickerSheet(
              documents: world.documents,
              selected: selected,
              pick: () async => (name: 'new.txt', bytes: Uint8List.fromList(utf8.encode(text))),
            ),
          ),
        ),
      );
      await settle(tester);
      await tester.tap(find.text('Upload a document'));
      await settle(tester);
    }

    bool? ticked(WidgetTester tester, String name) =>
        tester.widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, name)).value;

    testWidgets('without the small AI, its download is offered right here', (tester) async {
      world.phone.installed.clear();
      await openSheet(tester, 'Employees get 21 days.');
      expect(find.text('Download the AI for documents first.'), findsOneWidget);
      expect(find.textContaining('One download of 334 MB'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Download'), findsOneWidget);
    });

    testWidgets('with all documents the new one is simply there', (tester) async {
      await openSheet(tester, 'Employees get 21 days.');
      expect(ticked(tester, 'new.txt'), false);
      expect(ticked(tester, 'All documents'), true);
    });

    testWidgets('with chosen documents the new one is chosen too', (tester) async {
      await world.addDocument('d1', 'HR policy.pdf');
      await openSheet(tester, 'Employees get 21 days.', selected: ['d1']);
      expect(ticked(tester, 'HR policy.pdf'), true);
      expect(ticked(tester, 'new.txt'), true);
    });

    testWidgets('a refused file shows the reason', (tester) async {
      world.phone.installed.clear();
      await openSheet(tester, 'Employees get 21 days.');
      expect(find.text('Download the AI for documents first.'), findsOneWidget);
      expect(find.text('new.txt'), findsNothing);
    });
  });

  group('documents screen', () {
    PickedFile file(String text, {String name = 'new.txt'}) =>
        (name: name, bytes: Uint8List.fromList(utf8.encode(text)));

    Future<void> openDocuments(WidgetTester tester, {PickedFile? file}) async {
      addTearDown(world.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: DocumentsScreen(controller: world.documents, pick: () async => file),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    Future<void> add(WidgetTester tester) async {
      await tester.tap(find.text('Add a document'));
      await settle(tester);
    }

    testWidgets('empty', (tester) async {
      await openDocuments(tester);
      expect(find.textContaining('No documents yet'), findsOneWidget);
    });

    testWidgets('the small AI is needed first', (tester) async {
      world.phone.installed.clear();
      await openDocuments(tester, file: file('Hello world.'));
      expect(find.textContaining('One download of 334 MB'), findsOneWidget);
      await add(tester);
      expect(find.text('Download the AI for documents first.'), findsOneWidget);
    });

    testWidgets('add, see it ready, delete', (tester) async {
      await openDocuments(tester, file: file('Employees get 21 days.'));
      await add(tester);
      expect(find.text('new.txt'), findsOneWidget);
      expect(find.text('Ready'), findsOneWidget);
      await tester.tap(find.byTooltip('Delete new.txt'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(find.textContaining('No documents yet'), findsOneWidget);
    });

    testWidgets('a long list shows a new file, and the last file is above the button', (tester) async {
      tester.view.padding = const FakeViewPadding(bottom: 144);
      addTearDown(tester.view.reset);
      for (var i = 20; i > 0; i--) {
        await world.addDocument('d$i', 'file $i.pdf');
      }
      await openDocuments(tester, file: file('Employees get 21 days.'));
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -5000));
      await tester.pumpAndSettle();
      final last = tester.getBottomLeft(find.byTooltip('Delete file 20.pdf')).dy;
      expect(last, lessThan(tester.getTopLeft(find.byType(FloatingActionButton)).dy));
      await add(tester);
      expect(tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels, 0);
    });

    testWidgets('problems are shown in plain words', (tester) async {
      world.phone.failWith = const ApiException('x', 'The AI had a problem.');
      await openDocuments(tester, file: file('Employees get 21 days.'));
      await add(tester);
      expect(find.text('The AI had a problem.'), findsOneWidget);
      await tester.tap(find.byTooltip('Delete new.txt'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(find.textContaining('No documents yet'), findsOneWidget);
    });

    testWidgets('a file that is too large is refused', (tester) async {
      await openDocuments(
        tester,
        file: (name: 'big.pdf', bytes: Uint8List(DocumentsController.maxBytes + 1)),
      );
      await add(tester);
      expect(find.text('This file is larger than 20 MB.'), findsOneWidget);
    });
  });

  testWidgets('chats and messages that cannot be loaded offer a retry', (tester) async {
    await world.addChat('a', 'Safety rules');
    await world.addMessage('a', 'm1', 'Wear a helmet');
    final repo = FlakyRepository(world);
    await open(tester, repo: repo);
    await openDrawer(tester);
    expect(find.text('Your chats could not be loaded.'), findsOneWidget);
    repo.chatsFail = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(inDrawer(find.text('Safety rules')), findsOneWidget);
    await tester.tap(inDrawer(find.text('Safety rules')));
    await tester.pumpAndSettle();
    expect(find.text('This chat could not be loaded.'), findsOneWidget);
    repo.messagesFail = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Wear a helmet'), findsOneWidget);
  });
}

class FlakyRepository extends ChatRepository {
  FlakyRepository(FakeWorld world) : super(db: world.db, uid: 'u1');
  bool chatsFail = true, messagesFail = true;

  @override
  Stream<List<Chats>> watchChats({required int limit}) =>
      chatsFail ? Stream.error(StateError('no access')) : super.watchChats(limit: limit);

  @override
  Stream<List<Message>> watchMessages(String chatId) =>
      messagesFail ? Stream.error(StateError('no access')) : super.watchMessages(chatId);
}
