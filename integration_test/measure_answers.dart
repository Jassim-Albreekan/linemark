import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:linemark/Providers/api_exception.dart';
import 'package:linemark/Providers/assistant.dart';
import 'package:linemark/Providers/chat_repository.dart';
import 'package:linemark/Providers/cloud_ai.dart';
import 'package:linemark/Providers/documents.dart';
import 'package:linemark/Providers/message_model.dart';
import 'package:linemark/Providers/phone_ai.dart';
import 'package:linemark/config.dart';
import 'package:linemark/rag/answers.dart';
import 'package:linemark/rag/split.dart';
import 'package:linemark/rag/text.dart';
import 'package:path_provider/path_provider.dart';

/// Which questions of eval/questions.jsonl: `test` are the 20 kept aside, `tune` the other 40.
const _split = String.fromEnvironment('SPLIT', defaultValue: 'test');

/// eval/questions.jsonl and test/golden/passages.json, copied here with adb.
const _files = '/data/local/tmp/linemark';

/// Asks the AI on the phone the questions of the evaluation, one time each. The search, the prompt, the model and the
/// citations are those of the app. Only the saving of chats is left out. eval/README.md has the commands.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  void say(String text) => debugPrint('MEASURE $text', wrapWidth: 900);

  final ai = LlamaPhoneAi(
    getApplicationSupportDirectory().then((d) => '${d.path}/ai'),
    host: AppConfig.modelHost,
  );
  while (!ai.known) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  if (!PhoneModel.values.every(ai.has)) return say('Download the AI in the app first.');

  List<Map<String, dynamic>> rows(String name) => [
    for (final line in File('$_files/$name').readAsLinesSync()) jsonDecode(line) as Map<String, dynamic>,
  ];
  final golden = jsonDecode(File('$_files/passages.json').readAsStringSync()) as Map<String, dynamic>;
  await measure(ai, golden, rows('questions.jsonl').where((q) => q['split'] == _split), say);
}

/// Asks every question once. eval/languages_test.dart uses this too, on a computer.
Future<void> measure(
  PhoneAi ai,
  Map<String, dynamic> golden,
  Iterable<Map<String, dynamic>> questions,
  void Function(String) say,
) async {
  final passages = [
    for (final MapEntry(key: name, :value) in golden.entries)
      if (!name.startsWith('_'))
        for (final p in value['passages'] as List)
          (
            name,
            Passage(
              List<String>.from(p['sentences'] as List),
              List<int?>.from(p['pages'] as List),
              p['heading'] as String?,
            ),
          ),
  ];
  final documents = _Documents(ai, passages);
  for (final (_, p) in passages) {
    documents.vectors.add(await ai.embedPassage(p.heading, p.content));
  }
  say('${passages.length} passages');

  final assistant = Assistant(
    chats: _Chats(),
    documents: documents,
    phone: ai,
    cloud: CloudAi(base: Uri(), token: ({refresh = false}) async => ''),
  );
  final count = <String, int>{};
  void add(String name, bool right) => count[name] = (count[name] ?? 0) + (right ? 1 : 0);
  var number = 0, refusable = 0;
  for (final q in questions) {
    final question = q['question'] as String, evidence = searchText((q['evidence'] ?? '') as String);
    var text = '';
    var sources = const <Citation>[];
    try {
      final answer = assistant.ask(
        chatId: 'c',
        questionId: 'q',
        question: question,
        model: assistant.models.first,
      );
      await for (final event in answer) {
        if (event is AnswerText) text += event.text;
        if (event is AnswerCitations) sources = event.items;
      }
    } on ApiException catch (e) {
      text = 'ERROR ${e.code}';
    }
    bool proves(String document, String words) =>
        document == q['document'] && searchText(words).contains(evidence);
    final cited = {for (final s in sources) s.chunkId};
    final none = q['type'] == 'none';
    if (none) {
      refusable++;
      add('refused', sources.isEmpty);
    } else {
      number++;
      add('found', documents.last.any((h) => proves(h.documentName, h.passage.content)));
      add(
        'cited',
        documents.last.any((h) => cited.contains(h.id) && proves(h.documentName, h.passage.content)),
      );
      add('quoted', sources.any((s) => proves(s.documentName, s.quote)));
    }
    final spoken = languageOf(text);
    add('language', spoken == 'other' || spoken == languageOf(question));
    say('${q['id']} | $question | ${text.replaceAll('\n', ' ')} | expected: ${q['answer'] ?? 'refusal'}');
  }
  say('RESULT $number with an answer, $refusable without: $count');
}

/// Forgets everything, so each question stands alone.
class _Chats implements ChatRepository {
  @override
  Future<List<Turn>> history(
    String chatId,
    int limit, {
    Set<String> skip = const {},
    String? onlyModel,
  }) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// The same search as in the app, over passages from a file.
class _Documents extends ChangeNotifier implements DocumentsController {
  _Documents(this._ai, this._passages);
  final PhoneAi _ai;
  final List<(String, Passage)> _passages;
  final vectors = <List<double>>[];
  List<Hit> last = const [];

  @override
  List<Document> get ready => const [];

  @override
  Future<bool> hasAny(List<String> ids) async => true;

  @override
  Future<List<Hit>> search(String question, List<String> ids) async {
    final wanted = await _ai.embedQuestion(question);
    final hits = [
      for (final (i, (name, passage)) in _passages.indexed)
        Hit(
          id: '$i',
          documentId: name,
          documentName: name,
          passage: passage,
          similarity: similarity(wanted, packVector(vectors[i])),
        ),
    ]..sort((a, b) => b.similarity.compareTo(a.similarity));
    return last = hits.first.similarity < DocumentsController.minSimilarity
        ? const []
        : hits.take(6).toList();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
