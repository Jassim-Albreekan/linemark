import '../rag/text.dart';
import 'chats_model.dart';

/// A passage or a web page that supports an answer.
class Citation {
  const Citation({
    required this.number,
    required this.chunkId,
    required this.documentId,
    required this.documentName,
    required this.quote,
    this.page,
    this.heading,
    this.url,
  });

  final int number;
  final String chunkId, documentId, documentName, quote;
  final int? page;

  /// The section, for files without page numbers (Word and text).
  final String? heading;

  /// The web page, if the answer comes from the internet.
  final Uri? url;

  factory Citation.fromMap(Map<String, dynamic> map) => Citation(
    number: (map['number'] as num?)?.toInt() ?? 0,
    chunkId: readString(map['chunkId']),
    documentId: readString(map['documentId']),
    documentName: cleanName(readString(map['documentName'])),
    quote: readString(map['quote']),
    page: (map['page'] as num?)?.toInt(),
    heading: map['heading'] as String?,
    url: _webAddress(map['url']),
  );

  /// Only normal web addresses. Anything else could start another app.
  static Uri? _webAddress(Object? value) {
    final uri = Uri.tryParse(readString(value));
    return uri != null && (uri.isScheme('https') || uri.isScheme('http')) && uri.host.isNotEmpty ? uri : null;
  }

  static List<Citation> listFrom(Object? value) => value is List
      ? [
          for (final item in value)
            if (item is Map) Citation.fromMap(Map<String, dynamic>.from(item)),
        ]
      : const [];
}

/// One question or answer. An answer also has its sources.
class Message {
  const Message({
    required this.messageId,
    required this.message,
    required this.isSentByMe,
    this.sentTime,
    this.status = 'complete',
    this.errorCode,
    this.citations = const [],
  });

  final String messageId, message;
  final bool isSentByMe;
  final DateTime? sentTime;

  /// `complete`, `stopped`, `error`, or `streaming` while the answer is being written.
  final String status;
  final String? errorCode;
  final List<Citation> citations;

  factory Message.fromMap(Map<String, dynamic> map, {String id = ''}) => Message(
    messageId: id.isNotEmpty ? id : readString(map['messageId']),
    message: readString(map['message']),
    isSentByMe: map['isSentByMe'] == true,
    sentTime: readTime(map['sentTime']),
    status: map['status'] as String? ?? 'complete',
    errorCode: map['errorCode'] as String?,
    citations: Citation.listFrom(map['citations']),
  );
}
