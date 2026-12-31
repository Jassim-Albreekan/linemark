import 'package:cloud_firestore/cloud_firestore.dart';

import '../words.dart';

/// Reads a time from Firestore. It is null for a moment after a local write, and missing in old records.
DateTime? readTime(Object? value) => switch (value) {
  Timestamp t => t.toDate(),
  DateTime d => d,
  _ => null,
};

/// Firestore can hold anything, so a wrong type becomes an empty text.
String readString(Object? value) => value is String ? value : '';

/// One chat in the list: its title, its time and the documents it may use.
class Chats {
  const Chats({
    required this.chatId,
    required this.chatTitle,
    this.lastmessageTime,
    this.titleSource,
    this.documentIds = const [],
  });

  final String chatId, chatTitle;
  final DateTime? lastmessageTime;

  /// `default`, `auto` or `user`. Null in records from the old version of the app.
  final String? titleSource;

  /// The documents this chat uses. Empty means all of them.
  final List<String> documentIds;

  /// "First chat" comes from the old version of the app.
  bool get needsTitle =>
      titleSource == 'default' ||
      (titleSource == null && const ['New chat', 'First chat'].contains(chatTitle));

  factory Chats.fromMap(Map<String, dynamic> map, {String id = ''}) {
    final title = readString(map['chatTitle']).trim();
    final ids = map['documentIds'];
    return Chats(
      chatId: id.isNotEmpty ? id : readString(map['chatId']),
      chatTitle: title.isEmpty ? 'New chat' : title,
      lastmessageTime: readTime(map['lastmessageTime']),
      titleSource: map['titleSource'] as String?,
      documentIds: ids is List ? ids.whereType<String>().toList() : const [],
    );
  }
}

/// The name on the screen. A chat that has none yet is a "New chat" in every language.
String chatName(Chats? chat, L10n words) =>
    chat == null || (chat.needsTitle && chat.chatTitle == 'New chat') ? words.newChat : chat.chatTitle;
