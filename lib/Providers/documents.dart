import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../rag/answers.dart';
import '../rag/read_file.dart';
import '../rag/split.dart';
import '../rag/text.dart';
import 'api_exception.dart';
import 'chats_model.dart';
import 'originals.dart';
import 'paper_reader.dart';
import 'phone_ai.dart';

/// One document of the user. Its text is saved apart, in parts.
class Document {
  const Document({
    required this.id,
    required this.fileName,
    required this.status,
    this.errorMessage,
    this.pageCount,
    this.parts = 0,
    this.progress,
  });

  final String id, fileName;

  /// `processing`, `ready` or `failed`. Only finished documents are saved.
  final String status;
  final String? errorMessage;
  final int? pageCount;
  final int parts;

  /// From 0 to 1, while it is processed.
  final double? progress;

  bool get isWorking => status == 'processing';
}

/// A saved document with everything the search needs.
class _Loaded {
  _Loaded(this.passages, this.vectors);
  final List<Passage> passages;
  final List<Int8List> vectors;
}

/// The user's documents: reads files on the phone, saves their passages in Firestore and searches them.
///
/// `users/{uid}/documents/{id}` has the name, and `parts/{n}` below it up to [_perPart] passages each. That
/// keeps the number of reads low, and parts never change, so Firestore's copy on the phone is enough later.
class DocumentsController extends ChangeNotifier {
  DocumentsController({required this.db, required this.uid, required this.ai, required this.originals}) {
    _watch();
  }

  static const maxBytes = 20 * 1024 * 1024;
  static const maxDocuments = 50;
  static const extensions = ['pdf', 'docx', 'txt', 'md'];
  static const _perPart = 100;
  static const _top = 6;

  /// Below this, a passage has little to do with the question. Measured with eval/phone_search.py.
  static const minSimilarity = 0.25;

  final FirebaseFirestore db;
  final String uid;
  final PhoneAi ai;
  final Originals originals;

  StreamSubscription<void>? _sub;
  final _firstList = Completer<void>();
  final _loaded = <String, Future<_Loaded>>{};
  final _working = <String, Document>{}; // being read, or failed. Not saved
  final _failed = <String, List<Passage>>{}; // to try them again
  final _sent = <String>{}; // saved, but not yet in the list from Firestore
  Future<void>? _resumed;
  List<Document>? _saved;
  Future<void> _queue = Future.value();
  bool _disposed = false;

  bool failed = false;
  bool uploading = false;

  /// Called when Firestore refuses to save or delete something.
  void Function()? onSaveFailed;

  /// Null while loading. New files come first.
  List<Document>? get documents => _saved == null
      ? null
      : [..._working.values.toList().reversed, ..._saved!.where((d) => !_working.containsKey(d.id))];

  List<Document> get ready => [...?_saved];

  /// Documents that are not saved yet: signing out would lose them.
  int get unfinished => max(_working.length, uploading ? 1 : 0);

  bool get isWorking => uploading || _working.values.any((d) => d.isWorking);

  CollectionReference<Map<String, dynamic>> get _documents =>
      db.collection('users').doc(uid).collection('documents');

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _watch() {
    _sub?.cancel();
    failed = false;
    _sub = _documents
        .orderBy('createdAt', descending: true)
        .snapshots()
        .listen(
          (s) {
            _saved = [
              for (final d in s.docs)
                // Vectors of another search model cannot be compared.
                if (d.data()['embedder'] == PhoneAi.embedder)
                  Document(
                    id: d.id,
                    fileName: readString(d.data()['fileName']),
                    status: 'ready',
                    pageCount: (d.data()['pageCount'] as num?)?.toInt(),
                    parts: (d.data()['parts'] as num?)?.toInt() ?? 0,
                  ),
            ];
            _loaded.removeWhere((id, _) => _saved!.every((d) => d.id != id));
            final ids = {for (final d in s.docs) d.id};
            _sent.removeAll(ids);
            _resumed ??= _resume(
              sent: !s.metadata.hasPendingWrites,
            ).catchError((Object _) {}, test: (e) => e is Exception);
            // The copy on the phone may not know all documents yet.
            if (!s.metadata.isFromCache) {
              // One that the server refused was in the list for a moment. Its files are still needed.
              _quietly(
                _resumed!.then((_) async {
                  final waiting = await originals.waiting();
                  await originals.keepOnly({...ids, ..._working.keys, ..._sent, ...waiting.keys});
                }),
              );
            }
            if (!_firstList.isCompleted) _firstList.complete();
            _notify();
          },
          onError: (_) {
            failed = true;
            _notify();
          },
        );
  }

  Future<void> refresh() async {
    if (failed) _watch();
    _notify();
  }

  // ---- Adding and deleting -----------------------------------------------------------------------

  static String _idOf(Uint8List bytes) => sha256.convert(bytes).toString().substring(0, 32);

  /// Reads the file and returns the document's ID. Throws an [ApiException] for the user if the file is refused.
  /// The slow part goes on after that.
  ///
  /// Throws [PicturePages] if some pages are only pictures. Then the caller lets the user read them, and calls this
  /// again with all these pages in [read]. [paper] is for a scan with the camera: nobody else has its photos.
  Future<String> upload(
    String name,
    Uint8List bytes, {
    Map<int, ReadPage> read = const {},
    bool paper = false,
  }) async {
    // A scan never leaves the phone, and it has few pages.
    if (bytes.length > maxBytes && !paper) {
      throw const ApiException('file_too_large', 'This file is larger than 20 MB.');
    }
    checkAi();
    // The same file gets the same ID, so it can never be there twice.
    final id = _idOf(bytes);
    if (_working[id]?.isWorking ?? ready.any((d) => d.id == id)) {
      throw const ApiException('already_added', 'This file is already in your documents.');
    }
    checkRoom();
    final fileName = cleanName(name);
    uploading = true;
    _notify();
    try {
      final file = await readFile(
        bytes,
        read: {for (final MapEntry(key: page, :value) in read.entries) page: value.blocks(page)},
        paper: paper,
      );
      if (_disposed) return id; // signed out meanwhile
      _working[id] = Document(
        id: id,
        fileName: fileName,
        status: 'processing',
        pageCount: file.pages,
        progress: 0,
      );
      if (file.pages != null) {
        final lines = {for (final MapEntry(key: page, :value) in read.entries) page: value.printed};
        // Somebody took these photos and corrected the words. Closing the app now must not lose that.
        final todo = read.isEmpty
            ? null
            : jsonEncode({
                'name': fileName,
                'pages': file.pages,
                'passages': [for (final p in file.passages) _toJson(p)],
              });
        _quietly(originals.keep(id, bytes, read: lines, paper: paper, todo: todo));
      }
      _queue = _queue.then((_) => _process(id, file.passages));
      unawaited(_queue);
      return id;
    } on BadFile catch (e) {
      throw e.code == 'scanned' ? PicturePages(e.pages) : ApiException(e.code, e.message);
    } finally {
      uploading = false;
      _notify();
    }
  }

  /// Goes on with the documents that were not finished when the app was closed.
  Future<void> _resume({required bool sent}) async {
    for (final MapEntry(key: id, value: todo) in (await originals.waiting()).entries) {
      if (_disposed) return;
      if (_working.containsKey(id)) continue;
      if (ready.any((d) => d.id == id)) {
        if (sent) await originals.finished(id);
        continue;
      }
      final saved = jsonDecode(todo) as Map<String, dynamic>;
      _working[id] = Document(
        id: id,
        fileName: saved['name'] as String,
        status: 'processing',
        pageCount: saved['pages'] as int?,
        progress: 0,
      );
      final passages = [...(saved['passages'] as List).cast<Map<String, dynamic>>().map(_fromJson)];
      _queue = _queue.then((_) => _process(id, passages));
      unawaited(_queue);
    }
    _notify();
  }

  /// Throws if no document can be added now.
  void checkAi() {
    if (!ai.has(PhoneModel.search)) {
      throw const ApiException('needs_download', 'Download the AI for documents first.');
    }
  }

  void checkRoom() {
    if (ready.length + _working.values.where((d) => d.isWorking).length >= maxDocuments) {
      throw const ApiException('too_many_documents', 'You have $maxDocuments documents. Delete one first.');
    }
  }

  /// Tries a failed document again. Nobody has to choose, or photograph, it a second time.
  void again(String id) {
    final passages = _failed.remove(id), d = _working[id];
    if (passages == null || d == null) return;
    _working[id] = Document(
      id: id,
      fileName: d.fileName,
      status: 'processing',
      pageCount: d.pageCount,
      progress: 0,
    );
    _notify();
    _queue = _queue.then((_) => _process(id, passages));
    unawaited(_queue);
  }

  Future<void> _process(String id, List<Passage> passages) async {
    final d = _working[id];
    if (d == null) return; // deleted while it waited
    _failed.remove(id);
    void show(String status, {double? progress, String? error}) {
      _working[id] = Document(
        id: id,
        fileName: d.fileName,
        status: status,
        pageCount: d.pageCount,
        progress: progress,
        errorMessage: error,
      );
      _notify();
    }

    try {
      final vectors = <Int8List>[];
      for (final (i, p) in passages.indexed) {
        vectors.add(packVector(await ai.embedPassage(p.heading, p.content)));
        if (_disposed || !_working.containsKey(id)) return; // then nothing of it is saved
        show('processing', progress: (i + 1) / passages.length);
      }
      // Only a document that is really saved can lose what is needed to make it again.
      _save(id, d, passages, vectors, then: () => _quietly(originals.finished(id)));
      _loaded[id] = Future.value(_Loaded(passages, vectors));
      _sent.add(id);
      _working.remove(id);
    } catch (e) {
      // Also an Error, or the queue would stop for every later file.
      _failed[id] = passages;
      show('failed', error: e is ApiException ? e.message : 'This file could not be processed. Try again.');
    }
    _notify();
  }

  static Map<String, dynamic> _toJson(Passage p) => {
    's': p.sentences,
    'p': p.pages,
    'h': p.heading,
    if (p.open.isNotEmpty) 'o': [...p.open],
    if (p.paper) 'c': true,
  };

  static Passage _fromJson(Map<String, dynamic> p) => Passage(
    [...p['s'] as List],
    [...p['p'] as List],
    p['h'] as String?,
    open: {...?p['o'] as List?},
    paper: p['c'] == true,
  );

  /// All records together, so half a document can never be saved.
  void _save(
    String id,
    Document d,
    List<Passage> passages,
    List<Int8List> vectors, {
    required void Function() then,
  }) {
    final batch = db.batch();
    final ref = _documents.doc(id);
    var parts = 0;
    for (var i = 0; i < passages.length; i += _perPart) {
      final end = min(i + _perPart, passages.length);
      batch.set(ref.collection('parts').doc('${parts++}'), {
        // As one text: Firestore would make an index entry for every value of a list.
        'passages': jsonEncode([for (final p in passages.sublist(i, end)) _toJson(p)]),
        'vectors': Blob(
          Uint8List.fromList([for (final v in vectors.sublist(i, end)) ...v.buffer.asUint8List()]),
        ),
      });
    }
    batch.set(ref, {
      'fileName': d.fileName,
      'pageCount': d.pageCount,
      'passageCount': passages.length,
      'parts': parts,
      'embedder': PhoneAi.embedder,
      'createdAt': FieldValue.serverTimestamp(),
    });
    _commit(batch, then: then);
  }

  /// Without internet Firestore keeps the change and sends it later, so nobody waits for it here.
  void _commit(WriteBatch batch, {void Function()? then}) =>
      unawaited(batch.commit().then((_) => then?.call()).catchError((_) => onSaveFailed?.call()));

  /// The document matters more than its pages. For example, the phone can be full.
  void _quietly(Future<void> work) => unawaited(work.catchError((Object _) {}, test: (e) => e is Exception));

  /// Keeps the file of a document that was added on another phone.
  Future<void> attach(String id, Uint8List bytes) async {
    if (_idOf(bytes) != id) {
      throw const ApiException('other_file', 'This is a different file. Choose the same one.');
    }
    await originals.keep(id, bytes);
  }

  Future<void> delete(String id) async {
    _quietly(originals.delete(id));
    _failed.remove(id);
    if (_working.remove(id) != null) {
      _notify();
      return;
    }
    final d = ready.where((d) => d.id == id).firstOrNull;
    if (d == null) return;
    final batch = db.batch();
    for (var i = 0; i < d.parts; i++) {
      batch.delete(_documents.doc(id).collection('parts').doc('$i'));
    }
    batch.delete(_documents.doc(id));
    _commit(batch);
  }

  // ---- Searching ---------------------------------------------------------------------------------

  /// The finished documents for a chat. No [ids] means all of them.
  Future<List<Document>> _chosen(List<String> ids) async {
    if (_saved == null && !failed) {
      await _firstList.future.timeout(
        const Duration(seconds: 20),
        onTimeout: () => throw ApiException.offline,
      );
    }
    return [...ready.where((d) => ids.isEmpty || ids.contains(d.id))];
  }

  Future<bool> hasAny(List<String> ids) async => (await _chosen(ids)).isNotEmpty;

  /// The best passages first. All vectors are compared: with 50 documents that still takes well under a second.
  Future<List<Hit>> search(String question, List<String> ids) async {
    final documents = await _chosen(ids);
    final wanted = await ai.embedQuestion(question);
    final hits = <Hit>[];
    for (final d in documents) {
      final loaded = await _load(d);
      for (final (i, vector) in loaded.vectors.indexed) {
        hits.add(
          Hit(
            id: '${d.id}/$i',
            documentId: d.id,
            documentName: d.fileName,
            passage: loaded.passages[i],
            similarity: similarity(wanted, vector),
          ),
        );
      }
    }
    hits.sort((a, b) => b.similarity.compareTo(a.similarity));
    return hits.isEmpty || hits.first.similarity < minSimilarity ? const [] : hits.take(_top).toList();
  }

  /// The full passage behind a citation.
  Future<String> passage(String id) async => (await passageOf(id)).content;

  Future<Passage> passageOf(String id) async {
    final [documentId, index] = id.split('/');
    final d = (await _chosen([documentId])).firstOrNull;
    final passage = d == null ? null : (await _load(d)).passages.elementAtOrNull(int.parse(index));
    if (passage == null) throw const ApiException('not_found', 'This document was deleted.');
    return passage;
  }

  Future<_Loaded> _load(Document d) => _loaded[d.id] ??= _read(d).catchError((Object e) {
    _loaded.remove(d.id);
    throw e is ApiException ? e : ApiException.offline;
  });

  Future<_Loaded> _read(Document d) async {
    final parts = _documents.doc(d.id).collection('parts');
    // They never change, so the copy on the phone is as good as the server.
    var saved = await parts.get(const GetOptions(source: Source.cache));
    if (saved.docs.length < d.parts) {
      saved = await parts
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 30), onTimeout: () => throw ApiException.offline);
    }
    if (saved.docs.length < d.parts) throw ApiException.offline;
    final docs = [...saved.docs]..sort((a, b) => int.parse(a.id).compareTo(int.parse(b.id)));
    final passages = <Passage>[], vectors = <Int8List>[];
    for (final part in docs) {
      final list = jsonDecode(part.data()['passages'] as String) as List;
      final bytes = (part.data()['vectors'] as Blob).bytes;
      final length = bytes.length ~/ list.length;
      for (final (i, p) in list.cast<Map<String, dynamic>>().indexed) {
        passages.add(_fromJson(p));
        vectors.add(Int8List.fromList(bytes.sublist(i * length, (i + 1) * length)));
      }
    }
    return _Loaded(passages, vectors);
  }

  @override
  void dispose() {
    _disposed = true;
    _sub?.cancel();
    super.dispose();
  }
}

/// One byte for each number instead of eight. The search results stay the same (test/documents_test.dart).
Int8List packVector(List<double> v) {
  final largest = v.fold(1e-9, (m, x) => max(m, x.abs()));
  return Int8List.fromList([for (final x in v) (x / largest * 127).round()]);
}

/// 1 = same meaning, 0 = unrelated.
double similarity(List<double> a, Int8List b) {
  var dot = 0.0, aa = 0.0, bb = 0;
  for (var i = 0; i < b.length; i++) {
    dot += a[i] * b[i];
    aa += a[i] * a[i];
    bb += b[i] * b[i];
  }
  return dot / (sqrt(aa * bb) + 1e-9);
}
