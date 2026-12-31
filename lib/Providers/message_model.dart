class Message {
  final String message, messageId;
  //  senderId;
  final DateTime sentTime;
  bool isSentByMe;

  Message({
    required this.message,
    required this.messageId,
    // required this.senderId,
    required this.sentTime,
    required this.isSentByMe,
  });

  Map<String, dynamic> toMap() {
    return {
      'message': message,
      'messageId': messageId,
      // 'senderId': senderId,
      'sentTime': sentTime,
      'isSentByMe': isSentByMe,
    };
  }

  factory Message.fromMap(Map<String, dynamic> map) {
    return Message(
      message: map['message'],
      messageId: map['messageId'],
      // senderId: map['senderId'],
      sentTime: map['sentTime'].toDate(),
      isSentByMe: map['isSentByMe'],
    );
  }
}
