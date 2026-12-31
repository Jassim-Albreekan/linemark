import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import 'ai_model.dart';
import 'api_exception.dart';
import 'assistant.dart';
import 'chat_repository.dart';
import 'chats_model.dart';
import 'message_model.dart';
import 'phone_ai.dart';

/// A question that is being answered, or that failed. Firestore replaces it once the answer is saved.
class _Pending {
  _Pending(this.questionId, this.question);

  final String questionId, question;
  late final Future<void> work;
  bool streaming = true;
  String text = '';
  List<Citation> citations = const [];
  String doneStatus = 'streaming';
  ApiException? error;

  String get answerId => '${questionId}_a';
}

/// Everything the chat screen shows. Each chat has its own pending answer, so chats never mix.
class ChatController extends ChangeNotifier {
  ChatController(this.assistant, {String Function()? newId}) : _newId = newId ?? const Uuid().v4 {
    assistant.phone.addListener(_notify);
    assistant.documents.addListener(_notify);
    _watchChats();
  }

  final Assistant assistant;
  ChatRepository get _repo => assistant.chats;
  final String Function() _newId;

  static const _pageSize = 30;
  int _limit = _pageSize;
  StreamSubscription<List<Chats>>? _chatsSub;
  StreamSubscription<List<Message>>? _messagesSub;
  final Map<String, _Pending> _pending = {};

  /// Questions that failed, while the user already asked something else.
  final Map<String, List<_Pending>> _failed = {};
  final Set<String> _deleting = {};
  List<Chats>? _chats;
  List<Message>? _saved;
  bool _started = false; // true once a chat was opened, by us or by the user
  bool _disposed = false;

  bool chatsFailed = false;
  bool messagesFailed = false;

  /// The open chat. Null means a new chat, which is only created with its first question.
  String? chatId;

  /// Documents picked for a chat that does not exist yet.
  List<String> _newChatDocuments = const [];

  /// Called with the finished answer, so the screen can read it aloud after a voice question.
  void Function(String questionId, String answerId, String answer)? onAnswer;

  /// Null while loading.
  List<Chats>? get chats => _chats?.where((c) => !_deleting.contains(c.chatId)).toList();
  bool get hasMoreChats => (_chats?.length ?? 0) >= _limit;
  Chats? get chat => _chats?.where((c) => c.chatId == chatId).firstOrNull;
  List<String> get documentIds => chatId == null ? _newChatDocuments : chat?.documentIds ?? const [];
  bool get isAnswering => _pending[chatId]?.streaming ?? false;

  /// Any chat is answering, or a document is being read.
  bool get isBusy => assistant.documents.isWorking || _pending.values.any((p) => p.streaming);

  bool _isSaved(String messageId) => _saved?.any((m) => m.messageId == messageId) ?? false;

  /// What Firestore does not have yet: failed questions first, then the current one.
  List<_Pending> get _unsaved => [
    ...?_failed[chatId]?.where((p) => !_isSaved(p.questionId)),
    ?_pending[chatId],
  ];

  /// Saved messages plus the unsaved questions and answers. Null while loading.
  List<Message>? get messages {
    if (chatId == null) {
      // At the start the newest chat opens, if there is one.
      final known = _started || _chats != null || chatsFailed;
      return known ? const [] : null;
    }
    final unsaved = _unsaved;
    if (_saved == null && unsaved.isEmpty) return null;
    final hidden = {
      for (final p in unsaved) ...[p.questionId, p.answerId],
    };
    return [
      for (final m in _saved ?? const <Message>[])
        if (!hidden.contains(m.messageId)) m,
      for (final p in unsaved) ...[
        Message(messageId: p.questionId, message: p.question, isSentByMe: true),
        Message(
          messageId: p.answerId,
          message: p.text,
          isSentByMe: false,
          status: p.error != null ? 'error' : p.doneStatus,
          errorCode: p.error?.code,
          citations: p.citations,
        ),
      ],
    ];
  }

  /// The readable text of the pending answer's error.
  String? errorText(Message m) {
    for (final p in _unsaved) {
      if (p.error != null && p.answerId == m.messageId) return p.error!.message;
    }
    return m.status == 'error' ? 'This answer failed. Try again.' : null;
  }

  /// The last question has no answer, for example because the app was closed.
  bool get lastQuestionUnanswered =>
      _unsaved.isEmpty && (_saved?.isNotEmpty ?? false) && _saved!.last.isSentByMe;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  // ---- Models ------------------------------------------------------------------------------------

  List<AiModel> get models => assistant.models;

  /// The model for the next questions. Without a choice it is the first one, if this phone can run it.
  AiModel get model {
    final usable = models.where((m) => m.available);
    return usable.where((m) => m.id == _model).firstOrNull ?? usable.first;
  }

  String? _model;

  /// Called with a choice that the next start of the app may use again. Never with a paid one.
  void Function(String id)? onFreeModelChosen;

  void chooseModel(AiModel m) {
    if (!m.available) return;
    _model = m.id;
    if (m.free) onFreeModelChosen?.call(m.id);
    _notify();
  }

  /// Uses the choice of the last time, unless the user already chose one.
  void restoreModel(String id) {
    if (_model != null || !models.any((m) => m.id == id && m.free)) return;
    _model = id;
    _notify();
  }

  Map<String, AiStatus> _statuses = const {};

  AiStatus statusOf(AiModel m) {
    if (!m.onPhone) return _statuses[m.id] ?? (ok: null, text: 'Checking...');
    if (!m.available) return (ok: false, text: 'Not on this phone');
    final missing = missingBytes(assistant.phone, assistant.neededFor(m));
    return missing == 0
        ? (ok: true, text: 'Always available')
        : (ok: false, text: 'Needs one download of ${sizeText(missing)}');
  }

  /// Asks for the state of the online models. An old one is not shown in the meantime.
  Future<void> checkModels() async {
    _statuses = const {};
    _notify();
    try {
      _statuses = await assistant.cloud.status();
    } on ApiException catch (e) {
      final text = e.code == 'ai_not_configured' ? 'Not set up yet' : 'Not reachable right now';
      _statuses = {for (final m in models) m.id: (ok: false, text: text)};
    }
    _notify();
  }

  /// What must be downloaded before the next question can be answered.
  List<PhoneModel> get missing => assistant.neededFor(model);

  // ---- Chats -------------------------------------------------------------------------------------

  void _watchChats() {
    _chatsSub?.cancel();
    chatsFailed = false;
    _chatsSub = _repo
        .watchChats(limit: _limit)
        .listen(
          (list) {
            _chats = list;
            if (!_started) {
              list.isEmpty ? newChat() : openChat(list.first.chatId);
            }
            _notify();
          },
          onError: (_) {
            chatsFailed = true;
            _notify();
          },
        );
  }

  void retryChats() {
    _watchChats();
    _notify();
  }

  void loadMoreChats() {
    if (!hasMoreChats || chatsFailed) return;
    _limit += _pageSize;
    _watchChats();
  }

  void newChat() {
    _started = true;
    _messagesSub?.cancel();
    chatId = null;
    _saved = null;
    messagesFailed = false;
    _newChatDocuments = const [];
    _notify();
  }

  void openChat(String id) {
    _started = true;
    if (id == chatId && !messagesFailed) return;
    chatId = id;
    _watchMessages();
    _notify();
  }

  void retryMessages() {
    _watchMessages();
    _notify();
  }

  void _watchMessages() {
    final id = chatId!;
    _messagesSub?.cancel();
    _saved = null;
    messagesFailed = false;
    _messagesSub = _repo
        .watchMessages(id)
        .listen(
          (list) {
            _saved = list;
            _dropPendingIfSaved(id);
            _notify();
          },
          onError: (_) {
            messagesFailed = true;
            _notify();
          },
        );
  }

  /// Once Firestore has the finished answer, the pending copy is not needed any more.
  void _dropPendingIfSaved(String id) {
    final p = _pending[id];
    if (p == null || id != chatId) return;
    final saved = _saved?.where((m) => m.messageId == p.answerId).firstOrNull;
    if (saved == null || (saved.status != 'complete' && saved.status != 'stopped')) return;
    _pending.remove(id);
    if (p.streaming && saved.status == 'complete') onAnswer?.call(p.questionId, p.answerId, saved.message);
  }

  void renameChat(String id, String title) => _repo.renameChat(id, title);

  /// Hides the chat at once, and shows it again if it could not be deleted.
  Future<void> deleteChat(String id) async {
    assistant.stop(id);
    _deleting.add(id);
    if (id == chatId) {
      final next = chats?.firstOrNull;
      next == null ? newChat() : openChat(next.chatId);
    }
    _notify();
    try {
      await _repo.deleteChat(id);
      _pending.remove(id);
      _failed.remove(id);
      _chats?.removeWhere((c) => c.chatId == id);
    } finally {
      _deleting.remove(id);
      _notify();
    }
  }

  void setDocuments(List<String> ids) {
    if (chatId == null) {
      _newChatDocuments = ids;
      _notify();
    } else {
      _repo.setDocuments(chatId!, ids);
    }
  }

  // ---- Questions ---------------------------------------------------------------------------------

  /// Sends a question and returns its ID, or null if it cannot be sent now.
  String? send(String text) {
    final question = text.trim();
    if (question.isEmpty || isAnswering) return null;
    final isNew = chatId == null;
    final documents = documentIds;
    final id = chatId ?? _newId();
    _keepFailed(id);
    final p = _pending[id] = _Pending(_newId(), question);
    final needsTitle = isNew || (chat?.needsTitle ?? false);
    if (isNew) {
      _repo.createChat(id, documentIds: documents);
      chatId = id;
      _started = true;
      _watchMessages();
    }
    unawaited(p.work = _answer(id, p, documents, needsTitle));
    _notify();
    return p.questionId;
  }

  /// Keeps the text of a failed question when another one takes its place.
  void _keepFailed(String id) {
    final old = _pending[id];
    if (old?.error != null) (_failed[id] ??= []).add(old!);
  }

  /// Asks the same question again with the same ID, so it is never saved twice.
  void retry(Message answer) {
    final id = chatId;
    if (id == null || isAnswering) return;
    final questionId = answer.isSentByMe
        ? answer.messageId
        : answer.messageId.replaceFirst(RegExp(r'_a$'), '');
    final question =
        _unsaved.where((p) => p.questionId == questionId).firstOrNull?.question ??
        _saved?.where((m) => m.messageId == questionId).firstOrNull?.message;
    if (question == null) return;
    _keepFailed(id);
    _failed[id]?.removeWhere((p) => p.questionId == questionId);
    final p = _pending[id] = _Pending(questionId, question);
    unawaited(p.work = _answer(id, p, documentIds, chat?.needsTitle ?? false));
    _notify();
  }

  Future<void> _answer(String id, _Pending p, List<String> documents, bool needsTitle) async {
    try {
      final events = assistant.ask(
        chatId: id,
        questionId: p.questionId,
        question: p.question,
        model: model,
        documentIds: documents,
        needsTitle: needsTitle,
      );
      await for (final event in events) {
        if (_disposed || _pending[id] != p) return;
        switch (event) {
          case AnswerText():
            p.text += event.text;
          case AnswerCitations():
            p.citations = event.items;
          case AnswerDone():
            p.doneStatus = event.status;
        }
        if (id == chatId) _notify();
      }
      if (p.doneStatus == 'complete') onAnswer?.call(p.questionId, p.answerId, p.text);
    } on ApiException catch (e) {
      p.error = e;
    } catch (_) {
      // Also an Error, or the chat would wait forever.
      p.error = const ApiException('unknown', 'Something went wrong. Try again.');
    }
    p.streaming = false;
    _dropPendingIfSaved(id);
    _notify();
  }

  /// Stops every answer and waits until the text so far is saved. After signing out, Firestore refuses it.
  Future<void> stopAll() async {
    final running = [..._pending.values.where((p) => p.streaming)];
    _pending.keys.forEach(assistant.stop);
    await Future.wait([for (final p in running) p.work]);
  }

  /// Stops the running answer. The text so far stays.
  void stop() {
    if (isAnswering) assistant.stop(chatId!);
  }

  @override
  void dispose() {
    _disposed = true;
    assistant.phone.removeListener(_notify);
    assistant.documents.removeListener(_notify);
    _pending.keys.forEach(assistant.stop); // the text so far is saved
    _chatsSub?.cancel();
    _messagesSub?.cancel();
    super.dispose();
  }
}
