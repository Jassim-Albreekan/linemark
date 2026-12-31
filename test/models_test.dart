import 'dart:io';

import 'package:linemark/Providers/chat_repository.dart';
import 'package:linemark/Providers/chats_model.dart';
import 'package:linemark/Providers/message_model.dart';
import 'package:linemark/Providers/text_direction.dart';
import 'package:linemark/Providers/user_model.dart';
import 'package:linemark/Widgets/chat_drawer.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/widgets.dart';
import 'package:linemark/words.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only the one engine we use is built into the app; the others add 40 MB', () {
    expect(File('pubspec.yaml').readAsStringSync(), contains('llamadart_native_runtimes: [llama_cpp]'));
  });

  test('a chat accepts a Timestamp, a DateTime, null and missing fields', () {
    final time = DateTime(2026, 12, 30);
    expect(Chats.fromMap({'lastmessageTime': Timestamp.fromDate(time)}).lastmessageTime, time);
    expect(Chats.fromMap({'lastmessageTime': time}).lastmessageTime, time);
    expect(Chats.fromMap({'lastmessageTime': null}).lastmessageTime, null);
    final empty = Chats.fromMap({}, id: 'c1');
    expect((empty.chatId, empty.chatTitle, empty.documentIds.length), ('c1', 'New chat', 0));
  });

  test('a message accepts old records and odd values', () {
    final m = Message.fromMap({'message': 'hi', 'isSentByMe': true}, id: 'm1');
    expect((m.messageId, m.status, m.citations.length, m.sentTime), ('m1', 'complete', 0, null));
    expect(Message.fromMap({}).message, '');
    final cited = Message.fromMap({
      'citations': [
        {'number': 1, 'chunkId': 'c', 'documentName': 'HR.pdf', 'page': 3, 'quote': 'q'},
        {'number': 2, 'documentName': 'notes.docx', 'page': null},
        'nonsense',
      ],
    }).citations;
    expect(cited.map((c) => (c.number, c.page)), [(1, 3), (2, null)]);
  });

  test('text direction follows most of the letters', () {
    expect(directionOf('كم مدة الإجازة السنوية؟'), TextDirection.rtl);
    expect(directionOf('How long is annual leave?'), TextDirection.ltr);
    expect(directionOf('JLG 450 متى يتم فحص الرافعة؟'), TextDirection.rtl);
    expect(directionOf('123'), TextDirection.ltr);
    expect(withoutCitationMarks('21 days [1], paid [2][3].'), '21 days, paid.');
  });

  test('titles are trimmed and need 1 to 60 characters', () {
    expect(ChatRepository.cleanTitle('  Leave   rules '), 'Leave rules');
    expect(ChatRepository.cleanTitle('   '), null);
    expect(ChatRepository.cleanTitle('x' * 60), isNotNull);
    expect(ChatRepository.cleanTitle('x' * 61), null);
  });

  test('relative time', () {
    final now = DateTime(2026, 12, 30, 12);
    String at(Duration d) => relativeTime(now.subtract(d), english, now: now);
    expect(at(const Duration(seconds: 5)), 'now');
    expect(at(const Duration(minutes: 5)), '5 min ago');
    expect(at(const Duration(hours: 3)), '3 h ago');
    expect(at(const Duration(days: 1)), 'yesterday');
    expect(at(const Duration(days: 10)), '20/12/2026');
    expect(relativeTime(null, english), 'now');
  });

  test('the profile is created once and never overwritten', () async {
    final db = FakeFirebaseFirestore();
    await ensureUserProfile(db, uid: 'u1', email: 'ab@example.com');
    final ref = db.doc('users/u1');
    expect((await ref.get()).data(), {'userName': 'ab', 'userEmail': 'ab@example.com', 'userId': 'u1'});
    await ref.update({'userName': 'Changed'});
    await ensureUserProfile(db, uid: 'u1', email: 'ab@example.com', displayName: 'Google name');
    expect((await ref.get()).data()!['userName'], 'Changed');
    expect((await ref.collection('chats').get()).docs, isEmpty, reason: 'no "First chat" any more');
    await ensureUserProfile(db, uid: 'u2');
    expect((await db.doc('users/u2').get()).exists, true);
  });
}
