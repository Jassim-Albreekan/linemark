import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../rag/answers.dart';
import 'ai_model.dart';
import 'api_exception.dart';

/// OpenAI and OpenRouter, through our Firebase function (functions/main.py). The keys stay there, and the function counts the cost.
class CloudAi {
  CloudAi({required this.base, required this.token, http.Client? client}) : _http = client ?? http.Client();

  final Uri base;

  /// Returns the sign-in token. `refresh: true` asks Firebase for a new one.
  final Future<String?> Function({bool refresh}) token;
  final http.Client _http;

  static const _notSetUp = ApiException(
    'ai_not_configured',
    'The online AI is not set up yet. Use the AI on your phone.',
  );

  void close() => _http.close();

  /// Sends a request. If the token is old, gets a new one and tries once more.
  Future<http.StreamedResponse> _send(String path, Map<String, Object?> body) async {
    try {
      for (var attempt = 0; ; attempt++) {
        final request = http.Request('POST', Uri.parse('$base/$path'))
          ..headers['Content-Type'] = 'application/json; charset=utf-8'
          ..headers['Authorization'] = 'Bearer ${await token(refresh: attempt > 0) ?? ''}'
          ..body = jsonEncode(body);
        // A function that nobody used for a while needs some seconds to start.
        final response = await _http.send(request).timeout(const Duration(seconds: 60));
        if (response.statusCode < 400) return response;
        final error = _error(response.statusCode, await response.stream.bytesToString());
        final oldToken = error.code == 'invalid_token' || error.code == 'email_not_verified';
        if (!oldToken || attempt > 0) throw error;
      }
    } on ApiException {
      rethrow;
    } on Exception {
      throw ApiException.offline;
    }
  }

  static ApiException _error(int status, String body) {
    try {
      final error = (jsonDecode(body) as Map)['error'] as Map;
      return ApiException(error['code'] as String, error['message'] as String);
    } catch (_) {
      // Not from our function: Google answers like this when there is none at this address.
      return status == 404 || status == 403
          ? _notSetUp
          : const ApiException('server_error', 'The server had a problem. Try again.');
    }
  }

  static List<Map<String, Object>> _turns(List<Turn> history) => [
    for (final m in history) {'mine': m.mine, 'text': m.text},
  ];

  /// Yields text (String), and at the end the list of citations.
  Stream<Object> ask(
    String model,
    String question,
    String fullQuestion,
    List<Turn> history,
    List<Hit> hits,
  ) async* {
    final response = await _send('ask', {
      'model': model,
      'question': question,
      'fullQuestion': fullQuestion,
      'history': _turns(history),
      'sources': [
        for (final h in hits)
          {
            'id': h.id,
            'documentId': h.documentId,
            'documentName': h.documentName,
            'heading': h.passage.heading,
            'sentences': h.passage.sentences,
            'pages': h.passage.pages,
          },
      ],
    });
    var finished = false;
    var event = '';
    try {
      // The function gives up on OpenAI after 90 seconds, so a longer silence is a dead connection.
      final body = response.stream.timeout(const Duration(seconds: 120));
      await for (final line in body.transform(utf8.decoder).transform(const LineSplitter())) {
        if (line.startsWith('event: ')) {
          event = line.substring(7);
        } else if (line.startsWith('data: ')) {
          final data = jsonDecode(line.substring(6)) as Map<String, dynamic>;
          switch (event) {
            case 'token':
              yield data['text'] as String;
            case 'citations':
              yield data['items'] as List;
            case 'done':
              finished = true;
            case 'error':
              throw ApiException(data['code'] as String, data['message'] as String);
          }
        }
      }
    } on ApiException {
      rethrow;
    } on Exception {
      throw ApiException.offline;
    }
    if (!finished) throw ApiException.offline;
  }

  /// The state of the online models, by the id of the model.
  Future<Map<String, AiStatus>> status() async {
    final response = await _send('status', const {});
    try {
      final body = await response.stream.bytesToString().timeout(const Duration(seconds: 60));
      return {
        for (final MapEntry(:key, :value) in (jsonDecode(body) as Map<String, dynamic>).entries)
          key: (ok: (value as Map)['ok'] as bool, text: value['text'] as String),
      };
    } catch (_) {
      throw ApiException.offline;
    }
  }

  /// Deletes the account and everything of it in the cloud.
  Future<void> deleteAccount() => _send('delete', const {});

  /// A small task for OpenAI: `title` or `condense`.
  Future<String> small(String task, String question, [List<Turn> history = const []]) async {
    final response = await _send('small', {'task': task, 'question': question, 'history': _turns(history)});
    try {
      final body = await response.stream.bytesToString().timeout(const Duration(seconds: 60));
      return (jsonDecode(body) as Map)['text'] as String;
    } on Exception {
      throw ApiException.offline;
    }
  }
}
