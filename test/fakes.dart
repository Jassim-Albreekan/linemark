import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:linemark/Providers/api_exception.dart';
import 'package:linemark/Providers/assistant.dart';
import 'package:linemark/Providers/chat_controller.dart';
import 'package:linemark/Providers/chat_repository.dart';
import 'package:linemark/Providers/cloud_ai.dart';
import 'package:linemark/Providers/documents.dart';
import 'package:linemark/Providers/originals.dart';
import 'package:linemark/Providers/paper_reader.dart';
import 'package:linemark/Providers/phone_ai.dart';
import 'package:linemark/Providers/voice.dart';
import 'package:linemark/Widgets/glyphs.dart';
import 'package:linemark/Widgets/line_icon.dart';
import 'package:linemark/rag/answers.dart';
import 'package:linemark/rag/pages.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState, CustomPaint, Rect;
import 'package:flutter_test/flutter_test.dart' show Finder, WidgetTester, find;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// The states that Android sends when another app comes to the front, and back.
void leave(WidgetTester tester) => [
  AppLifecycleState.inactive,
  AppLifecycleState.hidden,
  AppLifecycleState.paused,
].forEach(tester.binding.handleAppLifecycleStateChanged);

void comeBack(WidgetTester tester) => [
  AppLifecycleState.hidden,
  AppLifecycleState.inactive,
  AppLifecycleState.resumed,
].forEach(tester.binding.handleAppLifecycleStateChanged);

/// An icon of the app.
Finder icon(Glyph glyph) => find.byWidgetPredicate((w) => w is LineIcon && w.glyph == glyph);

/// How far the icon [glyph] is on its way to its second shape, from 0 to 1.
double iconAt(WidgetTester tester, Glyph glyph) =>
    (tester.widget<CustomPaint>(find.descendant(of: icon(glyph), matching: find.byType(CustomPaint))).painter!
            as GlyphPainter)
        .time
        .value;

/// An AI that answers with fixed words. Texts with the same words are similar for it.
class FakePhoneAi extends PhoneAi {
  final installed = {...PhoneModel.values};
  final asked = <({String rules, List<Turn> messages})>[];

  String answer = 'Annual leave is 21 days [1].';
  String title = 'Annual leave days';

  /// The reply when the documents have nothing.
  String smallTalk = notCoveredMark;

  /// What it says when it is asked for the language of a question. Null for an error.
  String? language = 'French';
  Object? failWith; // an Exception or an Error

  /// Set to hold an answer open after its first word.
  Completer<void>? hold;

  /// Set to hold the reading of a document open.
  Completer<void>? holdReading;

  /// Completed when a held answer is cancelled.
  bool cancelled = false;

  @override
  bool known = true;
  @override
  bool tooSmall = false;
  @override
  double? progress;
  @override
  String? problem;
  @override
  bool has(PhoneModel model) => installed.contains(model);

  void change(void Function() how) {
    how();
    notifyListeners();
  }

  int released = 0;
  final downloads = <List<PhoneModel>>[];
  @override
  List<PhoneModel>? broken;
  @override
  Future<void> release() async => released++;
  @override
  Future<void> download(List<PhoneModel> models) async {
    downloads.add(models);
    change(() => progress = 0.25);
  }

  @override
  void cancelDownload() => change(() => progress = null);

  static List<double> vector(String text) {
    final v = List.filled(4096, 0.0);
    for (final word in RegExp(r'[\p{L}\p{N}]+', unicode: true).allMatches(text.toLowerCase())) {
      v[word[0]!.codeUnits.fold(7, (h, c) => (h * 31 + c) & 0xffff) % 4096] += 1;
    }
    final length = sqrt(v.fold(0.0, (s, x) => s + x * x));
    return length == 0 ? v : [for (final x in v) x / length];
  }

  @override
  Future<List<double>> embedQuestion(String question) async => vector(question);
  @override
  Future<List<double>> embedPassage(String? heading, String text) async {
    await holdReading?.future;
    if (failWith case final e?) {
      failWith = null;
      throw e;
    }
    return vector(text);
  }

  @override
  Stream<String> write(String rules, List<Turn> messages, {int maxTokens = 0}) async* {
    asked.add((rules: rules, messages: messages));
    if (rules == titleRules) {
      yield title;
      return;
    }
    if (rules == languageRules) {
      yield language ?? (throw const ApiException('phone_ai_failed', 'A problem'));
      return;
    }
    if (failWith case final e?) {
      failWith = null;
      throw e;
    }
    if (rules == condenseRules) {
      yield 'full: ${messages.last.text.split('\n').last}';
      return;
    }
    final words = (rules == chatRules ? smallTalk : answer).split(' ');
    yield words.first;
    if (hold != null) {
      try {
        await hold!.future;
        hold = null;
      } finally {
        cancelled = true;
      }
    }
    yield ' ${words.skip(1).join(' ')}';
  }
}

class FakeOriginals extends Originals {
  FakeOriginals()
    : super(Future.value(Directory('${Directory.systemTemp.createTempSync('originals').path}/files')));

  /// Set to make keeping a file fail.
  Exception? failure;

  @override
  Future<void> keep(
    String id,
    Uint8List pdf, {
    Map<int, List<Printed>> read = const {},
    bool paper = false,
    String? todo,
  }) => failure == null ? super.keep(id, pdf, read: read, paper: paper, todo: todo) : Future.error(failure!);
}

class FakeDb extends FakeFirebaseFirestore {
  /// Set to make the rules refuse everything that is saved.
  bool refuses = false;

  @override
  WriteBatch batch() => refuses ? _RefusedBatch() : super.batch();
}

class _RefusedBatch implements WriteBatch {
  @override
  void noSuchMethod(Invocation invocation) {}
  @override
  Future<void> commit() => Future.error(FirebaseException(plugin: 'firestore', code: 'permission-denied'));
}

/// The whole app without a phone, without Firebase and without OpenAI.
class FakeWorld {
  final db = FakeDb();
  final phone = FakePhoneAi();
  final requests = <http.BaseRequest>[];
  final bodies = <Map<String, dynamic>>[];

  /// What our Firebase function answers.
  List<(String, Object)> events = [
    ('token', {'text': 'From '}),
    ('token', {'text': 'OpenAI'}),
    ('citations', {'items': <Object>[]}),
    ('done', {'status': 'complete'}),
  ];

  Map<String, Object> status = {
    'online': {'ok': true, 'text': 'Available: 42 free questions left today'},
    'paid': {'ok': false, 'text': 'Recharge needed: no credit left'},
  };

  /// Set to make the next request fail with this answer.
  (int, String)? failWith;

  late final cloud = CloudAi(
    base: Uri.parse('https://test/ai'),
    token: ({bool refresh = false}) async => refresh ? 'new-token' : 'old-token',
    client: MockClient.streaming(_handle),
  );
  late final documents = DocumentsController(db: db, uid: 'u1', ai: phone, originals: originals);
  late final originals = FakeOriginals();
  late final repo = ChatRepository(db: db, uid: 'u1');
  late final assistant = Assistant(chats: repo, documents: documents, phone: phone, cloud: cloud);
  int _clock = 0;

  CollectionReference<Map<String, dynamic>> get chats => db.collection('users/u1/chats');

  Timestamp _next() => Timestamp.fromDate(DateTime(2026, 12, 30, 10).add(Duration(minutes: _clock++)));

  Future<void> addChat(String id, String title, {Map<String, dynamic> more = const {}}) =>
      chats.doc(id).set({'chatId': id, 'chatTitle': title, 'lastmessageTime': _next(), ...more});

  Future<void> addMessage(
    String chat,
    String id,
    String text, {
    bool mine = false,
    String? status,
    List<Object>? citations,
  }) => chats.doc(chat).collection('messages').doc(id).set({
    'messageId': id,
    'message': text,
    'isSentByMe': mine,
    'sentTime': _next(),
    'status': ?status,
    'citations': ?citations,
  });

  /// A finished document with one passage, as the app saves it.
  Future<void> addDocument(
    String id,
    String name, {
    List<String>? sentences,
    int? pages,
    int? page,
    Set<int>? open,
    bool paper = false,
  }) async {
    final s = sentences ?? ['Employees get 21 days of annual leave.', 'Unused days move to the next year.'];
    await db.doc('users/u1/documents/$id/parts/0').set({
      'passages': jsonEncode([
        {
          's': s,
          'p': [for (final _ in s) page],
          'h': null,
          'o': ?open?.toList(),
          if (paper) 'c': true,
        },
      ]),
      'vectors': Blob(packVector(FakePhoneAi.vector(s.join(' '))).buffer.asUint8List()),
    });
    await db.doc('users/u1/documents/$id').set({
      'fileName': name,
      'pageCount': pages,
      'passageCount': 1,
      'parts': 1,
      'embedder': PhoneAi.embedder,
      'createdAt': _next(),
    });
  }

  Future<http.StreamedResponse> _handle(http.BaseRequest request, http.ByteStream body) async {
    requests.add(request);
    bodies.add(jsonDecode(utf8.decode(await body.toBytes())) as Map<String, dynamic>);
    http.StreamedResponse reply(int status, String text) =>
        http.StreamedResponse(Stream.value(utf8.encode(text)), status);
    if (failWith case (final status, final text)) {
      failWith = null;
      return reply(status, text);
    }
    if (request.url.path == '/ai/status') return reply(200, jsonEncode(status));
    if (request.url.path == '/ai/small') {
      return reply(200, jsonEncode({'text': 'small ${bodies.last['task']}'}));
    }
    return reply(
      200,
      [for (final (name, data) in events) 'event: $name\ndata: ${jsonEncode(data)}\n\n'].join(),
    );
  }

  ChatController controller() {
    var n = 0;
    return ChatController(assistant, newId: () => 'id-${++n}');
  }

  void dispose() => documents.dispose();
}

class FakeVoice extends Voice {
  final spoken = <String>[];
  void Function(String, bool)? onWords;
  String? language;

  @override
  Future<bool> listen({required void Function(String words, bool isFinal) onWords, String? language}) async {
    this.language = language;
    this.onWords = onWords;
    listening = true;
    return true;
  }

  void _setSpeaking(String? id) {
    speakingId = id;
    notifyListeners();
  }

  @override
  Future<void> speak(String id, String text) async {
    spoken.add(text);
    _setSpeaking(id);
  }

  @override
  Future<void> stopSpeaking() async => _setSpeaking(null);
  @override
  Future<void> stopListening() async => listening = false;

  int quieted = 0;
  @override
  Future<void> quiet() async => quieted++;
}

/// A PDF with these [lines] on its first page, written by hand. More [pages] are empty.
Uint8List smallPdf(List<String> lines, {String more = '', int pages = 1}) {
  final text = [
    for (final (i, line) in lines.indexed) 'BT /F 20 Tf 40 ${600 - 40 * i} Td ($line) Tj ET',
  ].join('\n');
  final kids = [for (var i = 0; i < pages; i++) i == 0 ? '3 0 R' : '${5 + i} 0 R'].join(' ');
  return ascii.encode('''%PDF-1.4
1 0 obj <</Type/Catalog/Pages 2 0 R>> endobj
2 0 obj <</Type/Pages/Kids[$kids]/Count $pages>> endobj
3 0 obj <</Type/Page/Parent 2 0 R/MediaBox[0 0 500 700]$more/Contents 4 0 R/Resources<</Font<</F 5 0 R>>>>>> endobj
4 0 obj <</Length ${text.length}>> stream
$text
endstream endobj
5 0 obj <</Type/Font/Subtype/Type1/BaseFont/Helvetica>> endobj
${[for (var i = 1; i < pages; i++) '${5 + i} 0 obj <</Type/Page/Parent 2 0 R/MediaBox[0 0 500 700]>> endobj'].join('\n')}
trailer <</Root 1 0 R>>
%%EOF''');
}

/// Rows of words, one row below the other. A word with a `?` at its end was hard to read.
ReadPage readPage(List<String> rows, {double gap = .01, bool fromRight = false}) => ReadPage([
  for (final (y, row) in rows.indexed)
    ReadRow([
      for (final (x, word) in row.split(' ').indexed)
        ReadWord(
          word.replaceAll('?', ''),
          word.endsWith('?') ? 40 : 96,
          Rect.fromLTWH(fromRight ? .8 - x * (.1 + gap) : .1 + x * (.1 + gap), .1 + .1 * y, .1, .03),
        ),
    ], newParagraph: true),
]);

class FakeReader implements PaperReader {
  FakeReader(this.pages);

  /// What it reads, page after page.
  final List<ReadPage> pages;
  int asked = 0, stopped = 0;

  /// Set to hold a page open.
  Completer<void>? hold;
  void Function(double)? progress;
  Object? failure;

  @override
  Future<ReadPage> read(Uint8List gray, int width, int height, void Function(double) progress) async {
    this.progress = progress;
    await hold?.future;
    if (failure case final e?) {
      failure = null;
      throw e;
    }
    return pages[asked++];
  }

  @override
  Future<void> stop() async => stopped++;
}
