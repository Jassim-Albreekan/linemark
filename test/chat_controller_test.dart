import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:linemark/app_name.dart';
import 'package:linemark/Providers/api_exception.dart';
import 'package:linemark/Providers/chat_controller.dart';
import 'package:linemark/Providers/phone_ai.dart';
import 'package:linemark/Providers/sign_out.dart';
import 'package:linemark/rag/answers.dart';
import 'package:linemark/rag/split.dart' show mostTokensIn;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mock_exceptions/mock_exceptions.dart';

import 'fakes.dart';

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

const question = 'How many days of annual leave?';
const answer = 'Annual leave is 21 days [1].';

void main() {
  late FakeWorld world;
  late ChatController chat;

  setUp(() => world = FakeWorld());
  tearDown(() {
    chat.dispose();
    world.dispose();
  });

  Future<void> start({bool withDocument = true}) async {
    if (withDocument) await world.addDocument('d1', 'HR.pdf', page: 4);
    chat = world.controller();
    await settle();
  }

  void choosePaid() => chat.chooseModel(chat.models.last);
  void chooseOnline() => chat.chooseModel(chat.models[1]);
  List<String> texts() => [...?chat.messages?.map((m) => m.message)];
  Future<List<Map<String, dynamic>>> saved() async => [
    for (final d
        in (await world.chats.doc(chat.chatId).collection('messages').orderBy('sentTime').get()).docs)
      d.data(),
  ];

  test('no chats: starts with a new chat that is not saved yet', () async {
    await start();
    expect(chat.chatId, null);
    expect(chat.messages, isEmpty);
    expect((await world.chats.get()).docs, isEmpty);
  });

  test('busy while a chat is answering or a document is read', () async {
    await world.addChat('old', 'Old');
    await start();
    expect(chat.isBusy, false);
    final hold = world.phone.hold = Completer();
    chat.send(question);
    await settle();
    chat.newChat(); // the other chat still answers
    expect((chat.isAnswering, chat.isBusy), (false, true));
    hold.complete();
    await settle();
    expect(chat.isBusy, false);
    await world.documents.upload('notes.txt', utf8.encode('The office opens at 8 in the morning.'));
    expect(chat.isBusy, true);
    await settle();
    expect(chat.isBusy, false);
  });

  test('a free choice is remembered, the paid one never', () async {
    await start();
    final saved = <String>[];
    chat.onFreeModelChosen = saved.add;
    chooseOnline();
    choosePaid();
    chat.chooseModel(chat.models.first);
    expect(saved, [chat.models[1].id, chat.models.first.id]);
  });

  test('the remembered model is used, unless the user was faster', () async {
    await start();
    chat.restoreModel(chat.models[1].id);
    expect(chat.model.id, chat.models[1].id);
    choosePaid();
    chat.restoreModel(chat.models[1].id);
    expect(chat.model.id, chat.models.last.id);
    expect(chat.model.free, false);
  });

  test('a remembered paid or unknown model is ignored', () async {
    await start();
    chat.restoreModel(chat.models.last.id);
    chat.restoreModel('an old name');
    expect(chat.model.id, chat.models.first.id);
  });

  test('until the list of chats is there, an empty chat is only a guess', () async {
    await world.addChat('a', 'Safety');
    chat = world.controller();
    expect(chat.messages, null);
    chat.newChat(); // the user wants one
    expect(chat.messages, isEmpty);
  });

  test('without chats, or if they cannot be loaded, the chat is empty', () async {
    await start();
    expect(chat.messages, isEmpty);
    chat.dispose();
    chat = world.controller()..chatsFailed = true;
    expect(chat.messages, isEmpty);
  });

  test('opens the newest chat, newest first in the list', () async {
    await world.addChat('old', 'Old');
    await world.addChat('new', 'New');
    await start();
    expect(chat.chatId, 'new');
    expect(chat.chats!.map((c) => c.chatTitle), ['New', 'Old']);
  });

  test('the first question creates the chat, streams, saves both messages and gets a title', () async {
    await start();
    final seen = <String>[];
    chat.addListener(() => seen.add(texts().lastOrNull ?? ''));
    expect(chat.send('  $question '), 'id-2');
    expect(chat.isAnswering, true);
    expect(texts(), [question, '']);
    await settle();
    expect(chat.isAnswering, false);
    expect(seen, contains('Annual'), reason: 'text appears while it is written');
    expect(texts(), [question, answer]);
    expect((chat.chat!.chatTitle, chat.chat!.titleSource), ('Annual leave days', 'auto'));
    final [q, a] = await saved();
    expect((q['messageId'], q['isSentByMe'], q['message']), ('id-2', true, question));
    expect((a['messageId'], a['isSentByMe'], a['status']), ('id-2_a', false, 'complete'));
    expect(a['citations'], [
      {
        'number': 1,
        'chunkId': 'd1/0',
        'documentId': 'd1',
        'documentName': 'HR.pdf',
        'page': 4,
        'heading': null,
        'quote': 'Employees get 21 days of annual leave.',
      },
    ]);
    expect(await world.documents.passage('d1/0'), contains('Unused days'));
    expect(world.requests, isEmpty, reason: 'the free model sends nothing to the cloud');
  });

  test('an empty question, or a second one during an answer, is not sent', () async {
    await start();
    expect(chat.send('   '), null);
    world.phone.hold = Completer();
    chat.send(question);
    await settle();
    expect(chat.send('two'), null);
  });

  test('stop ends the answer at once and keeps the text so far', () async {
    await start();
    world.phone.hold = Completer();
    chat.send(question);
    await settle();
    chat.stop();
    await settle();
    expect(chat.isAnswering, false);
    expect((texts().last, chat.messages!.last.status), ('Annual', 'stopped'));
    expect((await saved()).last['status'], 'stopped');
  });

  test('switching chats during an answer does not mix them', () async {
    await world.addChat('other', 'Other');
    await world.addMessage('other', 'm1', 'old message');
    await start();
    chat.newChat();
    final hold = world.phone.hold = Completer();
    chat.send(question);
    await settle();
    final newChat = chat.chatId!;
    chat.openChat('other');
    await settle();
    expect(texts(), ['old message']);
    expect(chat.isAnswering, false, reason: 'only the other chat is answering');
    chat.openChat(newChat);
    await settle();
    expect(texts(), [question, 'Annual']);
    expect(chat.isAnswering, true);
    hold.complete();
    await settle();
    expect(texts(), [question, answer]);
  });

  test('small talk needs no documents and no search', () async {
    await start(withDocument: false);
    world.phone.answer = 'Hello there.';
    chat.send('Hi!');
    await settle();
    expect(texts(), ['Hi!', 'Hello there.']);
    expect(world.phone.asked.first.messages.single.text, 'Hi!');
  });

  for (final withDocument in [true, false]) {
    test('small talk in any words gets a friendly reply, documents: $withDocument', () async {
      await start(withDocument: withDocument);
      world.phone.smallTalk = 'I am fine, thanks!';
      chat.send('Hey buddy, how is it going?');
      await settle();
      expect(texts().last, 'I am fine, thanks!');
      expect((chat.messages!.last.status, chat.messages!.last.errorCode), ('complete', null));
    });
  }

  test('a problem while deciding about small talk still gives the fixed reply', () async {
    await start(withDocument: false);
    world.phone.failWith = const ApiException('phone_ai_failed', 'A problem');
    chat.send('Hey buddy, how is it going?');
    await settle();
    expect(texts().last, noDocuments(false));
  });

  test('stopping while it decides about small talk saves no reply', () async {
    await start(withDocument: false);
    final hold = world.phone.hold = Completer();
    world.phone.smallTalk = 'I am fine';
    chat.send('Hey buddy, how is it going?');
    await settle();
    chat.stop();
    await settle();
    expect(chat.isAnswering, false);
    expect(texts().last, '');
    hold.complete();
  });

  test('a long text is not small talk', () async {
    await start(withDocument: false);
    chat.send('word ' * 60);
    await settle();
    expect(world.phone.asked.where((a) => a.rules == chatRules), isEmpty);
    expect(texts().last, noDocuments(false));
  });

  test('a question about facts without a passage that fits is never answered by the AI', () async {
    await start(withDocument: false);
    chat.send(question);
    await settle();
    expect(texts().last, noDocuments(false));
    expect(chat.messages!.last.errorCode, 'no_documents');
    await world.addDocument('d1', 'HR.pdf');
    await settle();
    chat.send('ما هو سعر الذهب؟');
    await settle();
    expect(texts().last, notCovered(true));
    expect(world.phone.asked.where((a) => a.rules.startsWith(answerRules)), isEmpty);
  });

  test('a follow-up is completed for the search and sees the conversation without source numbers', () async {
    await start();
    chat.send(question);
    await settle();
    chat.send('And annual leave next year?');
    await settle();
    final condense = world.phone.asked.singleWhere((a) => a.rules == condenseRules);
    expect(condense.messages.single.text, contains('Assistant: Annual leave is 21 days.\n'));
    final last = world.phone.asked.last;
    expect(last.messages.map((m) => m.mine), [true, false, true]);
    expect(last.messages[1].text, 'Annual leave is 21 days.');
    expect(last.messages.last.text, contains('(In full: full: And annual leave next year?)'));
  });

  test('the AI is told in which language to answer', () async {
    await start();
    Future<String> lineFor(String text) async {
      chat.send(text);
      await settle();
      return world.phone.asked
          .lastWhere((a) => a.rules.startsWith(answerRules))
          .messages
          .last
          .text
          .split('\n')
          .last;
    }

    expect(await lineFor('What is the annual leave?'), 'Answer in English.');
    expect(world.phone.asked.where((a) => a.rules == languageRules), isEmpty, reason: 'no extra waiting');
    expect(await lineFor('Annual leave, combien ?'), 'Answer in French.');
    world.phone.language = 'I do not know';
    expect(await lineFor('Annual leave, quand ?'), 'Answer in the language of the question.');
    world.phone.language = null;
    expect(await lineFor('Annual leave, pourquoi ?'), 'Answer in the language of the question.');
    expect(chat.messages!.last.status, 'complete');
  });

  test('an error can be retried, and the question is saved only once', () async {
    await start();
    world.phone.failWith = const ApiException('phone_ai_failed', 'A problem');
    chat.send(question);
    await settle();
    final failed = chat.messages!.last;
    expect((failed.status, chat.errorText(failed)), ('error', 'A problem'));
    expect(await saved(), hasLength(1), reason: 'errors are not saved');
    chat.retry(failed);
    await settle();
    expect(texts(), [question, answer]);
    expect(await saved(), hasLength(2));
  });

  test('the AI must be downloaded first', () async {
    await start();
    world.phone.change(world.phone.installed.clear);
    expect(chat.missing, PhoneModel.values);
    chat.send(question);
    await settle();
    expect(chat.messages!.last.errorCode, 'needs_download');
    choosePaid();
    expect(chat.missing, [PhoneModel.search], reason: 'documents are always searched on the phone');
    world.phone.change(() => world.phone.installed.addAll(PhoneModel.values));
    expect(chat.missing, isEmpty);
  });

  test('a phone with too little memory uses the free online model', () async {
    world.phone.tooSmall = true;
    await start();
    expect((chat.model.id, chat.model.price), ('online', 'Free'));
    chat.chooseModel(chat.models.first);
    expect(chat.model.id, 'online');
  });

  test('the state of the online models is unknown until it is checked', () async {
    await start();
    String text(int i) => chat.statusOf(chat.models[i]).text;
    expect((text(0), text(1), text(2)), ('Always available', 'Checking...', 'Checking...'));
    await chat.checkModels();
    expect(chat.statusOf(chat.models[1]), (ok: true, text: 'Available: 42 free questions left today'));
    expect(chat.statusOf(chat.models[2]).ok, false);
    world.failWith = (500, 'oops');
    await chat.checkModels();
    expect(chat.statusOf(chat.models[1]), (ok: false, text: 'Not reachable right now'));
  });

  group('the free online model', () {
    test('gets the question and the passages, with one request for each question', () async {
      await start();
      chooseOnline();
      chat.send(question);
      await settle();
      expect(texts(), [question, 'From OpenAI']);
      expect(chat.chat!.chatTitle, question, reason: 'a title would use up a second free request');
      chat.send('And then?');
      await settle();
      expect(world.requests.map((r) => r.url.path), ['/ai/ask', '/ai/ask']);
      expect(world.bodies.map((b) => b['model']), ['online', 'online']);
      expect((world.bodies.first['sources'] as List).single['documentName'], 'HR.pdf');
      expect(world.bodies.last['fullQuestion'], '$question And then?', reason: 'for the search');
      expect((world.bodies.last['history'] as List).length, 2);
      expect([for (final m in await saved()) m['model']], List.filled(4, 'online'));
      expect(world.phone.asked, isEmpty);
    });

    test('needs only the small AI for documents on the phone', () async {
      await start();
      world.phone.change(world.phone.installed.clear);
      chooseOnline();
      expect(chat.missing, [PhoneModel.search]);
    });

    test('every service gets only its own part of the chat', () async {
      await start();
      chat.send('Question for the phone?');
      await settle();
      chooseOnline();
      chat.send('Question for OpenRouter?');
      await settle();
      expect(world.bodies.last['history'], isEmpty);
      choosePaid();
      chat.send('Question for OpenAI?');
      await settle();
      expect(world.bodies.last['model'], 'paid');
      expect(jsonEncode({...world.bodies.last, 'sources': null}), isNot(contains('OpenRouter')));
      expect(
        jsonEncode(world.bodies.map((b) => {...b, 'sources': null}).toList()),
        isNot(contains('the phone')),
      );
    });
  });

  group('OpenAI', () {
    test('gets the question and the passages, and its answer is saved', () async {
      await start();
      choosePaid();
      const page = {'number': 1, 'documentName': 'Rates', 'url': 'https://example.com/'};
      world.events[2] = (
        'citations',
        {
          'items': [page],
        },
      );
      chat.send(question);
      await settle();
      expect(texts(), [question, 'From OpenAI']);
      expect(chat.chat!.chatTitle, 'small title');
      final ask = world.bodies.first;
      expect((ask['question'], ask['fullQuestion']), (question, question));
      expect(ask['history'], isEmpty);
      expect((ask['sources'] as List).single, {
        'id': 'd1/0',
        'documentId': 'd1',
        'documentName': 'HR.pdf',
        'heading': null,
        'sentences': ['Employees get 21 days of annual leave.', 'Unused days move to the next year.'],
        'pages': [4, 4],
      });
      expect((await saved()).last['citations'], [page]);
      expect(world.phone.asked, isEmpty, reason: 'the phone writes nothing');
    });

    test('also answers without documents, from the internet', () async {
      await start(withDocument: false);
      choosePaid();
      chat.send(question);
      await settle();
      expect(texts().last, 'From OpenAI');
      expect(world.bodies.first['sources'], isEmpty);
    });

    test('an old token is refreshed once', () async {
      await start();
      choosePaid();
      world.failWith = (401, '{"error": {"code": "invalid_token", "message": "Sign in again."}}');
      chat.send(question);
      await settle();
      expect(world.requests.take(2).map((r) => r.headers['Authorization']), [
        'Bearer old-token',
        'Bearer new-token',
      ]);
      expect(texts().last, 'From OpenAI');
    });

    for (final (name, status, body, message) in [
      (
        'a limit',
        429,
        jsonEncode({
          'error': {'code': 'hourly_limit', 'message': 'Too many questions.'},
        }),
        'Too many questions.',
      ),
      (
        'no function yet',
        404,
        '<html>Page not found</html>',
        'The online AI is not set up yet. Use the AI on your phone.',
      ),
      ('a broken function', 500, 'oops', 'The server had a problem. Try again.'),
    ]) {
      test('$name is explained', () async {
        await start();
        choosePaid();
        world.failWith = (status, body);
        chat.send(question);
        await settle();
        expect(chat.errorText(chat.messages!.last), message);
      });
    }

    test('an answer that is cut off is an error, not a finished answer', () async {
      await start();
      choosePaid();
      world.events.removeLast();
      chat.send(question);
      await settle();
      expect(chat.errorText(chat.messages!.last), ApiException.offline.message);
      expect(await saved(), hasLength(1));
    });

    test('an error in the middle of the answer is shown', () async {
      await start();
      choosePaid();
      world.events = [
        world.events.first,
        ('error', {'code': 'ai_unavailable', 'message': 'OpenAI has a problem.'}),
      ];
      chat.send(question);
      await settle();
      expect(chat.errorText(chat.messages!.last), 'OpenAI has a problem.');
    });
  });

  test('a finished answer is reported once, to read it aloud', () async {
    await start();
    final spoken = <String>[];
    chat.onAnswer = (questionId, answerId, answer) {
      expect(chat.messages!.map((m) => m.messageId), [questionId, answerId]);
      spoken.add(answer);
    };
    chat.send(question);
    await settle();
    expect(spoken, [answer]);
  });

  test('a failed question stays when the next one is asked', () async {
    await start();
    world.phone.failWith = const ApiException('x', 'A problem');
    chat.send(question);
    await settle();
    chat.send('How many unused days of annual leave?');
    await settle();
    expect(texts(), [question, 'How many unused days of annual leave?', answer]);
  });

  group('leaving the app for good', () {
    late List<String> done;
    late Directory notes;
    setUp(() {
      done = [];
      notes = Directory.systemTemp.createTempSync();
    });
    tearDown(() => notes.deleteSync(recursive: true));
    Future<void> never() => Completer<void>().future;
    Future<void> leave({
      String uid = 'ann',
      Future<void> Function()? stop,
      Future<void> Function()? sent,
      Object? problem,
    }) => leaveApp(
      uid: uid,
      notes: () async => notes,
      stop: stop ?? () async => done.add('stop'),
      sent: sent ?? () async => done.add('sent'),
      signOut: () async => done.add('signOut'),
      forget: () async {
        done.add('forget');
        if (problem != null) throw problem;
      },
    );

    test('sends everything, then deletes the copy on the phone', () async {
      await start();
      await leave();
      expect(done, ['stop', 'sent', 'signOut', 'forget']);
    });

    test('without internet the copy stays, because it holds unsent changes', () async {
      await start();
      await leave(sent: never);
      expect(done, ['stop', 'signOut']);
    });

    test('an answer that does not stop may still be saved, so the copy stays', () async {
      await start();
      await leave(stop: never);
      expect(done, ['signOut']);
    });

    test('the unsent changes of another person on this phone are kept, until they are sent', () async {
      await start();
      await leave(sent: never);
      done.clear();
      await leave(uid: 'bob');
      expect(done, ['stop', 'sent', 'signOut'], reason: 'the changes of ann are still in the copy');
      done.clear();
      await leave();
      expect(done.last, 'forget');
    });

    test('a problem while deleting the copy does not matter', () async {
      await start();
      await leave(problem: Exception('busy'));
      expect(done.last, 'forget');
    });

    test('signs out even if the notes cannot be read', () async {
      await start();
      await leaveApp(
        uid: 'ann',
        notes: () async => throw const FileSystemException(),
        stop: () async {},
        sent: never,
        signOut: () async => done.add('signOut'),
        forget: () async => done.add('forget'),
      );
      expect(done, ['signOut']);
    });
  });

  test('sign-out goes on when one of the services fails', () async {
    await start();
    final done = <String>[];
    await signOutOf([
      () async => throw Exception('no Google on this phone'),
      () async => done.add('facebook'),
    ], () async => done.add('firebase'));
    expect(done, ['facebook', 'firebase']);
  });

  test('a question without an answer, after a restart, can be retried', () async {
    await world.addChat('c', 'Chat');
    await world.addMessage('c', 'q1', question, mine: true);
    await start();
    expect(chat.lastQuestionUnanswered, true);
    chat.retry(chat.messages!.last);
    await settle();
    expect(texts(), [question, answer]);
    expect(chat.lastQuestionUnanswered, false);
    expect(chat.chat!.chatTitle, 'Chat', reason: 'only a new chat gets a title');
  });

  test('rename marks the title as chosen by the user, and the AI never replaces it', () async {
    await world.addChat('c', 'New chat', more: {'titleSource': 'default'});
    await start();
    chat.renameChat('c', '  My   title ');
    await settle();
    expect((chat.chat!.chatTitle, chat.chat!.titleSource), ('My title', 'user'));
    expect(() => chat.renameChat('c', ' '), throwsArgumentError);
    await world.repo.setAutoTitle('c', 'From the AI');
    await settle();
    expect(chat.chat!.chatTitle, 'My title');
  });

  test('deleting the open chat deletes its messages too and opens the next one', () async {
    await world.addChat('a', 'A');
    await world.addChat('b', 'B');
    for (var i = 0; i < 405; i++) {
      await world.addMessage('b', 'm$i', 'text');
    }
    await start();
    await chat.deleteChat('b');
    await settle();
    expect(chat.chatId, 'a');
    expect((await world.chats.doc('b').collection('messages').get()).docs, isEmpty);
    await chat.deleteChat('a');
    await settle();
    expect(chat.chatId, null);
    expect(chat.chats, isEmpty);
  });

  test('a chat comes back if it cannot be deleted', () async {
    await world.addChat('a', 'A');
    await start();
    whenCalling(
      Invocation.method(#delete, null),
    ).on(world.chats.doc('a')).thenThrow(FirebaseException(plugin: 'firestore', code: 'unavailable'));
    await expectLater(chat.deleteChat('a'), throwsA(isA<ApiException>()));
    expect(chat.chats!.single.chatId, 'a');
  });

  test('loads 30 chats at a time', () async {
    for (var i = 0; i < 35; i++) {
      await world.addChat('c$i', 'Chat $i');
    }
    await start();
    expect((chat.chats!.length, chat.hasMoreChats), (30, true));
    chat.loadMoreChats();
    await settle();
    expect((chat.chats!.length, chat.hasMoreChats), (35, false));
  });

  test('documents picked before the first question are saved with the chat and used', () async {
    await start();
    await world.addDocument('d2', 'Leave.pdf', sentences: ['Annual leave is 30 days.']);
    await settle();
    chat.setDocuments(['d1']);
    expect(chat.documentIds, ['d1']);
    chat.send(question);
    await settle();
    expect(chat.documentIds, ['d1']);
    expect(world.phone.asked.first.messages.last.text, isNot(contains('Leave.pdf')));
    chat.setDocuments([]);
    await settle();
    expect(chat.documentIds, isEmpty);
  });

  group('found in the review:', () {
    List<Object?> sentHistory() =>
        world.bodies.where((b) => b['task'] == null).last['history'] as List<Object?>;

    test('messages of the free model never go to OpenAI, those of the paid model do', () async {
      await start();
      chat.send(question);
      await settle();
      choosePaid();
      chat.send('Is that enough?');
      await settle();
      expect(sentHistory(), isEmpty);
      expect(
        jsonEncode(world.bodies.map((b) => {...b, 'sources': null}).toList()),
        isNot(contains('21 days')),
      );
      chat.send('And then?');
      await settle();
      expect(sentHistory(), [
        {'mine': true, 'text': 'Is that enough?'},
        {'mine': false, 'text': 'From OpenAI'},
      ]);
      expect([for (final m in await saved()) m['model']], ['free', 'free', 'paid', 'paid', 'paid', 'paid']);
    });

    test('a question without an answer is not in the conversation for the model', () async {
      await start();
      world.phone.failWith = const ApiException('phone_ai_failed', 'No.');
      chat.send(question);
      await settle();
      chat.send('How many days move to the next year?');
      await settle();
      expect(world.phone.asked.where((a) => a.rules.startsWith('You are $appName')).last.messages.length, 1);
    });

    test('an unexpected error does not leave the chat waiting forever', () async {
      await start();
      world.phone.failWith = StateError('broken');
      chat.send(question);
      await settle();
      expect(chat.isAnswering, false);
      chat.send(question);
      await settle();
      expect(texts().last, answer);
    });

    test('before signing out, a running answer is stopped and saved', () async {
      await start();
      world.phone.hold = Completer();
      chat.send(question);
      await settle();
      await chat.stopAll();
      expect(chat.isAnswering, false);
      await settle(); // the write is on its way
      expect((await saved()).last, containsPair('status', 'stopped'));
      expect((await saved()).last['message'], 'Annual');
    });

    test('passages full of numbers do not overfill the model', () async {
      final digits = [
        for (var i = 0; i < 9; i++)
          'annual leave days ${[for (var j = 0; j < 8; j++) 1000000 + i * 100 + j].join(' ')}',
      ];
      for (var i = 0; i < 6; i++) {
        await world.addDocument('n$i', 'Numbers $i.pdf', sentences: digits);
      }
      await start(withDocument: false);
      chat.send(question);
      await settle();
      final (:rules, :messages) = world.phone.asked.firstWhere((a) => a.rules.startsWith('You are $appName'));
      expect(messages.single.text, contains('Numbers'));
      expect(mostTokensIn(rules) + mostTokensIn(messages.single.text), lessThanOrEqualTo(4096 - 600));
    });
  });
}
