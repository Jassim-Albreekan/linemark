import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../rag/answers.dart' show Turn, withoutMarks;
import 'api_exception.dart';
import 'chats_model.dart';
import 'message_model.dart';

/// Chats and messages of one user in Firestore.
///
/// Without internet Firestore works on its copy on the phone and sends the changes later. So nothing here
/// waits for the server, except deleting a chat.
class ChatRepository {
  ChatRepository({required this.db, required this.uid});

  final FirebaseFirestore db;
  final String uid;

  static const maxTitle = 60;

  /// Called when Firestore refuses to save something.
  void Function()? onSaveFailed;

  CollectionReference<Map<String, dynamic>> get _chats => db.collection('users').doc(uid).collection('chats');
  CollectionReference<Map<String, dynamic>> _messages(String chatId) =>
      _chats.doc(chatId).collection('messages');

  /// Newest first.
  Stream<List<Chats>> watchChats({required int limit}) => _chats
      .orderBy('lastmessageTime', descending: true)
      .limit(limit)
      .snapshots()
      .map((s) => [for (final d in s.docs) Chats.fromMap(d.data(), id: d.id)]);

  /// Oldest first.
  Stream<List<Message>> watchMessages(String chatId) => _messages(chatId)
      .orderBy('sentTime')
      .limitToLast(200)
      .snapshots()
      .map((s) => [for (final d in s.docs) Message.fromMap(d.data(), id: d.id)]);

  void createChat(String chatId, {List<String> documentIds = const []}) => _save(
    _chats.doc(chatId).set({
      'chatId': chatId,
      'chatTitle': 'New chat',
      'titleSource': 'default',
      'createdAt': FieldValue.serverTimestamp(),
      'lastmessageTime': FieldValue.serverTimestamp(),
      if (documentIds.isNotEmpty) 'documentIds': documentIds,
    }),
  );

  /// Together with the time of the chat. That fails if the chat was deleted, so no message is left behind.
  void saveMessage(
    String chatId,
    String id, {
    required String text,
    required bool mine,
    required String model,
    String status = 'complete',
    List<Map<String, Object?>> citations = const [],
    String? errorCode,
  }) {
    final now = FieldValue.serverTimestamp();
    final batch = db.batch()
      ..update(_chats.doc(chatId), {'lastmessageTime': now})
      ..set(_messages(chatId).doc(id), {
        'messageId': id,
        'message': text,
        'isSentByMe': mine,
        'sentTime': now,
        'status': status,
        'citations': citations,
        'model': model,
        'errorCode': ?errorCode,
      });
    _save(batch.commit());
  }

  /// The last questions that have an answer, with their answers, oldest first.
  ///
  /// With [onlyModel] only what that service has already seen: talks with the AI on the phone stay there.
  Future<List<Turn>> history(
    String chatId,
    int limit, {
    Set<String> skip = const {},
    String? onlyModel,
  }) async {
    final rows = await _messages(chatId)
        .orderBy('sentTime')
        .limitToLast(limit + skip.length + 4)
        .get(const GetOptions(source: Source.cache)); // the open chat is always on the phone
    final messages = [
      for (final d in rows.docs)
        if (!skip.contains(d.id) && (onlyModel == null || d.data()['model'] == onlyModel))
          Message.fromMap(d.data(), id: d.id),
    ].where((m) => m.message.isNotEmpty && m.status != 'error').toList();
    // The models want user and assistant in turns. A question that failed has no answer.
    final pairs = [
      for (var i = 1; i < messages.length; i++)
        if (messages[i - 1].isSentByMe && !messages[i].isSentByMe) ...[messages[i - 1], messages[i]],
    ];
    return pairs
        .skip(pairs.length > limit ? pairs.length - limit : 0)
        .map((m) => (mine: m.isSentByMe, text: withoutMarks(m.message)))
        .toList();
  }

  /// Returns the cleaned title, or null if it is empty or too long.
  static String? cleanTitle(String title) {
    final clean = title.trim().replaceAll(RegExp(r'\s+'), ' ');
    return clean.isEmpty || clean.length > maxTitle ? null : clean;
  }

  void renameChat(String chatId, String title) {
    final clean = cleanTitle(title);
    if (clean == null) throw ArgumentError('A title needs 1 to $maxTitle characters.');
    _save(_chats.doc(chatId).update({'chatTitle': clean, 'titleSource': 'user'}));
  }

  /// Never replaces a title that the user chose in the meantime.
  Future<void> setAutoTitle(String chatId, String title) async {
    try {
      final chat = await _chats.doc(chatId).get(const GetOptions(source: Source.cache));
      if (!chat.exists || !Chats.fromMap(chat.data()!).needsTitle) return;
      _save(_chats.doc(chatId).update({'chatTitle': title, 'titleSource': 'auto'}));
    } on FirebaseException {
      // The chat is not on this phone any more.
    }
  }

  void setDocuments(String chatId, List<String> documentIds) =>
      _save(_chats.doc(chatId).update({'documentIds': documentIds}));

  /// The messages go first, because Firestore does not delete them with the chat. If this fails, the chat is
  /// still in the list and the user can try again.
  Future<void> deleteChat(String chatId) async {
    try {
      while (true) {
        final some = await _messages(
          chatId,
        ).limit(400).get(const GetOptions(source: Source.server)).timeout(const Duration(seconds: 20));
        final batch = db.batch();
        for (final d in some.docs) {
          batch.delete(d.reference);
        }
        final last = some.docs.length < 400;
        if (last) batch.delete(_chats.doc(chatId));
        await batch.commit().timeout(const Duration(seconds: 20));
        if (last) return;
      }
    } on Exception {
      throw ApiException.offline;
    }
  }

  void _save(Future<void> write) => unawaited(
    write.catchError((Object e) {
      // An answer can arrive after its chat was deleted. Then there is nothing to save.
      if (e is! FirebaseException || e.code != 'not-found') onSaveFailed?.call();
    }),
  );
}
