class Chats {
  final String chatId, chatTitle;
  final DateTime lastmessageTime;

  Chats({
    required this.chatId,
    required this.lastmessageTime,
    required this.chatTitle,
  });

  Map<String, dynamic> toMap() {
    return {
      'chatId': chatId,
      'lastmessageTime': lastmessageTime,
      'chatTitle': chatTitle,
    };
  }

  factory Chats.fromMap(Map<String, dynamic> map) {
    return Chats(
      chatId: map['chatId'] ?? '',
      chatTitle: map['chatTitle'] ?? '',
      lastmessageTime: map['lastmessageTime'] ?? DateTime.now(),
    );
  }
}
