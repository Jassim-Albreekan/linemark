import 'dart:async';

import '../rag/answers.dart';
import '../rag/split.dart' show mostTokensIn;
import '../rag/text.dart';
import 'ai_model.dart';
import 'api_exception.dart';
import 'chat_repository.dart';
import 'cloud_ai.dart';
import 'documents.dart';
import 'message_model.dart';
import 'phone_ai.dart';

/// One piece of an answer.
sealed class AnswerEvent {}

/// The next words of the answer.
class AnswerText extends AnswerEvent {
  AnswerText(this.text);
  final String text;
}

/// The sources the answer has used so far.
class AnswerCitations extends AnswerEvent {
  AnswerCitations(this.items);
  final List<Citation> items;
}

/// The end of the answer, and how it ended.
class AnswerDone extends AnswerEvent {
  AnswerDone(this.status);
  final String status;
}

class _Stopped implements Exception {}

/// Answers a question: finds passages, asks the chosen AI and saves both messages.
class Assistant {
  Assistant({required this.chats, required this.documents, required this.phone, required this.cloud});

  final ChatRepository chats;
  final DocumentsController documents;
  final PhoneAi phone;
  final CloudAi cloud;

  static const _phoneTokens = 4096; // what the phone's model can read and write together
  static const _answerTokens = 600;
  static const _pastMessages = 6;

  final _stops = <String, Completer<void>>{};

  /// The one on the phone is the first and the default.
  List<AiModel> get models => [
    AiModel(
      id: 'free',
      name: 'Gemma 4',
      free: true,
      available: !phone.tooSmall,
      note: phone.tooSmall
          ? 'This phone has too little memory for it.'
          : 'Runs on this phone, also without internet.',
    ),
    const AiModel(
      id: 'online',
      name: 'OpenRouter',
      free: true,
      available: true,
      note:
          'Runs in the cloud, on changing free models with a daily limit. '
          'Your questions to it and matching document text are sent to OpenRouter.',
    ),
    const AiModel(
      id: 'paid',
      name: 'OpenAI GPT-6.1 Terra',
      free: false,
      available: true,
      note:
          'Runs in the cloud and can search the internet. '
          'Your questions to it and matching document text are sent to OpenAI.',
    ),
  ];

  /// What must be downloaded before a question to this model can be answered.
  List<PhoneModel> neededFor(AiModel model) => [
    if (model.onPhone) ...PhoneModel.values else if (documents.ready.isNotEmpty) PhoneModel.search,
  ].where((m) => !phone.has(m)).toList();

  /// Stops the running answer of this chat. The text so far is saved.
  void stop(String chatId) {
    final stop = _stops[chatId];
    if (stop != null && !stop.isCompleted) stop.complete();
  }

  Stream<AnswerEvent> ask({
    required String chatId,
    required String questionId,
    required String question,
    required AiModel model,
    List<String> documentIds = const [],
    bool needsTitle = false,
  }) async* {
    final online = !model.onPhone;
    final stop = _stops[chatId] = Completer<void>();
    var text = '';
    var citations = const <Map<String, Object?>>[];
    String? code;
    void save(String status) => chats.saveMessage(
      chatId,
      '${questionId}_a',
      text: text,
      mine: false,
      model: model.id,
      status: status,
      citations: citations,
      errorCode: code,
    );
    try {
      chats.saveMessage(chatId, questionId, text: question, mine: true, model: model.id);
      if (neededFor(model).isNotEmpty) {
        throw ApiException(
          'needs_download',
          online ? 'Download the AI for documents first.' : 'Download the free AI for this phone first.',
        );
      }
      final arabic = languageOf(question) == 'ar';
      var hits = const <Hit>[];
      var history = const <Turn>[];
      var full = question;
      String? fixed; // a reply that needs no AI
      if (!isSmallTalk(question)) {
        final hasDocuments = await _orStop(documents.hasAny(documentIds), stop);
        if (!hasDocuments && !online) {
          fixed = documentIds.isEmpty ? noDocuments(arabic) : chosenGone(arabic);
          code = 'no_documents'; // the screen offers a button for it
        } else {
          history = await chats.history(
            chatId,
            _pastMessages,
            skip: {questionId, '${questionId}_a'},
            onlyModel: online ? model.id : null,
          );
          if (hasDocuments) {
            full = await _orStop(_condense(history, question, model, stop), stop);
            hits = await _orStop(documents.search(full, documentIds), stop);
            if (hits.isEmpty && !online) fixed = notCovered(arabic);
          }
        }
      }
      if (fixed != null) {
        final reply = await _smallTalk(question, stop);
        if (stop.isCompleted) throw _Stopped();
        if (reply != null) {
          fixed = reply;
          code = null;
        }
        yield AnswerText(text = fixed);
      } else if (online) {
        await for (final part in _until(cloud.ask(model.id, question, full, history, hits), stop)) {
          if (part is String) {
            text += part;
            yield AnswerText(part);
          } else if (part is List) {
            citations = [for (final c in part) Map<String, Object?>.from(c as Map)];
          }
        }
      } else {
        final language = hits.isEmpty ? null : sureLanguage(question) ?? await _language(question, stop);
        var prompt = promptFor(question, full, hits, language);
        int room() =>
            _phoneTokens - _answerTokens - mostTokensIn(prompt.rules) - mostTokensIn(prompt.message);
        while (room() < 0 && hits.length > 1) {
          hits = hits.sublist(0, hits.length - 1); // the best ones come first
          prompt = promptFor(question, full, hits, language);
        }
        final citer = Citer(hits);
        final turns = [..._newest(history, room()), (mine: true, text: prompt.message)];
        await for (final part in _until(phone.write(prompt.rules, turns, maxTokens: _answerTokens), stop)) {
          final shown = citer.add(part);
          citations = citer.items;
          if (shown.isEmpty) continue;
          text += shown;
          yield AnswerText(shown);
        }
        final rest = citer.finish();
        text += rest;
        citations = citer.items;
        if (rest.isNotEmpty) yield AnswerText(rest);
      }
      if (stop.isCompleted) throw _Stopped();
      if (text.trim().isEmpty) throw const ApiException('empty_answer', 'The AI gave no answer. Try again.');
      yield AnswerCitations(Citation.listFrom(citations));
      save('complete');
      // Not awaited: the answer is finished, and nobody should wait for the title.
      if (needsTitle) unawaited(_title(chatId, question, model));
      yield AnswerDone('complete');
    } on _Stopped {
      save('stopped');
      yield AnswerCitations(Citation.listFrom(citations));
      yield AnswerDone('stopped');
    } finally {
      if (_stops[chatId] == stop) _stops.remove(chatId);
    }
  }

  /// A friendly reply to small talk. Null for everything that needs facts, because those come from documents only.
  Future<String?> _smallTalk(String question, Completer<void> stop) async {
    if (question.length > 200) return null;
    try {
      final words = phone.write(chatRules, [(mine: true, text: question)], maxTokens: 100);
      final reply = (await _until(words, stop).join()).trim();
      return reply.isEmpty || reply.contains(notCoveredMark) ? null : reply;
    } on ApiException {
      return null;
    }
  }

  /// The English name of the language of a question, from the AI. A small AI answers in the language of the documents
  /// if nobody names another one.
  Future<String?> _language(String question, Completer<void> stop) async {
    final sample = languageSample(question);
    final start = sample.length > 300 ? sample.substring(0, 300) : sample;
    try {
      final words = phone.write(languageRules, [(mine: true, text: start)], maxTokens: 8);
      return languageName(await _until(words, stop).join());
    } on ApiException {
      return null;
    }
  }

  /// The newest messages that fit. The conversation must start with the user.
  static List<Turn> _newest(List<Turn> history, int room) {
    final out = <Turn>[];
    for (final m in history.reversed) {
      room -= mostTokensIn(m.text);
      if (room < 0) break;
      out.insert(0, m);
    }
    while (out.isNotEmpty && !out.first.mine) {
      out.removeAt(0);
    }
    return out;
  }

  /// Makes a follow-up question complete, because the search does not see the conversation.
  Future<String> _condense(List<Turn> history, String question, AiModel model, Completer<void> stop) async {
    if (history.isEmpty) return question;
    if (model.id == 'online') return _withLast(history, question);
    try {
      final text = !model.onPhone
          ? await cloud.small('condense', question, history)
          : await _until(
              phone.write(condenseRules, [
                (mine: true, text: condensePrompt(history, question)),
              ], maxTokens: 200),
              stop,
            ).join();
      final clean = squeeze(text);
      return clean.isEmpty || clean.length > 1000 ? question : clean;
    } on ApiException {
      return _withLast(history, question);
    }
  }

  /// The previous question usually holds the missing words.
  static String _withLast(List<Turn> history, String question) {
    final last = history.where((m) => m.mine).lastOrNull?.text ?? '';
    return '${last.length > 500 ? last.substring(0, 500) : last} $question'.trim();
  }

  /// The free online AI allows few requests a day, so it only answers: no title and no [_condense].
  Future<void> _title(String chatId, String question, AiModel model) async {
    final clean = squeeze(question);
    var title = '';
    try {
      title = model.id == 'online'
          ? ''
          : !model.onPhone
          ? await cloud.small('title', question)
          : await phone.write(titleRules, [(mine: true, text: question)], maxTokens: 40).join();
      title = squeeze(title).replaceAll(RegExp(r'''^["'“”«».؟?\s]+|["'“”«».؟?\s]+$'''), '');
    } on Exception {
      // The first words of the question are a good title too.
    }
    final fallback = String.fromCharCodes(clean.runes.take(40)).trim();
    await chats.setAutoTitle(
      chatId,
      title.isEmpty || title.length > ChatRepository.maxTitle ? fallback : title,
    );
  }

  static Future<T> _orStop<T>(Future<T> work, Completer<void> stop) =>
      Future.any([work, stop.future.then((_) => throw _Stopped())]);

  /// Ends at once when the user stops, also while the AI is still thinking.
  static Stream<T> _until<T>(Stream<T> source, Completer<void> stop) {
    StreamSubscription<T>? sub;
    final out = StreamController<T>();
    out
      ..onListen = () {
        sub = source.listen(out.add, onError: out.addError, onDone: out.close);
        unawaited(
          stop.future.then((_) {
            unawaited(sub?.cancel());
            unawaited(out.close());
          }),
        );
      }
      ..onCancel = () {
        unawaited(sub?.cancel());
      };
    return out.stream;
  }
}
