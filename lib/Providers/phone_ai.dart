import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:llamadart/llamadart.dart';

import '../rag/answers.dart' show Turn, withoutSigns;
import 'api_exception.dart';

/// The files that the phone downloads once. The address names one exact version, and the fingerprint proves
/// that the file is that version.
enum PhoneModel {
  /// Finds the passages that fit a question. Both AI models need it for documents.
  search(
    'ggml-org/embeddinggemma-300M-GGUF/resolve/0f741b5a6585bd53aeb15cd1372c56f2a0f65e12/embeddinggemma-300M-Q8_0.gguf',
    333590944,
    'b5ce9d77a3fc4b3b39ccb5643c36777911cc4eb46a66962eadfa3f5f60490d63',
  ),

  /// Writes the free answers.
  answers(
    'unsloth/gemma-4-E2B-it-qat-GGUF/resolve/66a399f68ddd113b06dff02fca9523e55465d11d/gemma-4-E2B-it-qat-UD-Q4_K_XL.gguf',
    2620370976,
    'e531007218dfab990486a5de7676a6932d6ea8dea233d1f698d7c21cf8a16889',
  );

  const PhoneModel(this.path, this.bytes, this.sha256);
  final String path, sha256;
  final int bytes;
}

/// The AI on this phone. Tests use a fake one.
abstract class PhoneAi extends ChangeNotifier {
  /// Changes when vectors of another kind are made. Those cannot be compared with older ones.
  static const embedder = 'embeddinggemma-300M-Q8';

  /// False until the app has looked which files are already here.
  bool get known;

  bool has(PhoneModel model);

  /// The free AI needs more memory than this phone has.
  bool get tooSmall;

  /// From 0 to 1. Null when nothing is downloading.
  double? get progress;

  /// Why the last download stopped.
  String? get problem;

  /// Downloads what is missing. An interrupted download goes on where it stopped.
  Future<void> download(List<PhoneModel> models);
  void cancelDownload();

  /// What a download wanted that broke by itself. Null after a cancel, and when there is not enough storage.
  List<PhoneModel>? get broken;

  /// Closes the loaded AIs after their current work: together they need 3 GB. The next question loads them again.
  Future<void> release();

  Future<List<double>> embedQuestion(String question);
  Future<List<double>> embedPassage(String? heading, String text);

  /// Writes the answer to the last message piece by piece. Cancelling the stream stops the AI.
  Stream<String> write(String rules, List<Turn> messages, {int maxTokens});
}

/// The search model reads a text in one step, so this is also the longest text it can take.
const searchTokens = 2048;

/// A size as people read it, such as 334 MB.
String sizeText(int bytes) =>
    bytes >= 1e9 ? '${(bytes / 1e9).toStringAsFixed(1)} GB' : '${(bytes / 1e6).round()} MB';

/// How much of these models is not on the phone yet.
int missingBytes(PhoneAi ai, List<PhoneModel> models) =>
    models.where((m) => !ai.has(m)).fold(0, (sum, m) => sum + m.bytes);

/// What an interrupted download already has on the phone.
int startedBytes(Directory dir) => !dir.existsSync()
    ? 0
    : dir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.part'))
          .fold(0, (sum, f) => sum + f.lengthSync());

/// Lets one task in at a time, in order.
class _Turnstile {
  Future<void> _last = Future.value();

  Future<void Function()> enter() async {
    final done = Completer<void>();
    final before = _last;
    _last = done.future;
    await before;
    return done.complete;
  }
}

/// The real AI on the phone. It runs with llama.cpp and needs no internet after the download.
class LlamaPhoneAi extends PhoneAi {
  /// [files] and [load] are for tests, which cannot start a real AI.
  LlamaPhoneAi(
    this.folder, {
    this.host = 'https://huggingface.co',
    Map<PhoneModel, String> files = const {},
    this.load = _load,
  }) : _files = {...files} {
    unawaited(_look());
  }

  final Future<String> folder;

  /// Tests on the emulator download from the computer.
  final String host;

  final Future<LlamaEngine> Function(String path, ModelParams params) load;
  static Future<LlamaEngine> _load(String path, ModelParams params) =>
      LlamaEngine.load(LlamaModel(ModelSource.path(path)), params: params);

  static const _contextTokens = 4096;
  static const _neededMemoryKb = 5000000; // phones sold with 6 GB show about 5.5
  static const _spareBytes = 500 * 1000 * 1000;

  final _manager = DefaultModelDownloadManager();
  final Map<PhoneModel, String> _files;
  final _engines = <PhoneModel, Future<LlamaEngine>>{};
  final _turns = {for (final m in PhoneModel.values) m: _Turnstile()};
  ModelDownloadCancelToken? _cancel;
  bool _disposed = false;

  @override
  bool known = false;
  @override
  bool tooSmall = false;
  @override
  double? progress;
  @override
  String? problem;
  @override
  List<PhoneModel>? broken;

  @override
  bool has(PhoneModel model) => _files.containsKey(model);

  ModelSource _source(PhoneModel m) => ModelSource.parse('$host/${m.path}');

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Null if the system does not tell. Then the model just tries to start.
  static Future<int?> _memoryKb() async {
    try {
      if (Platform.isIOS) return await const MethodChannel('linemark/paper').invokeMethod<int>('memory');
      final line = RegExp(r'MemTotal:\s+(\d+)').firstMatch(await File('/proc/meminfo').readAsString());
      return line == null ? null : int.parse(line[1]!);
    } on Exception {
      return null;
    }
  }

  /// Finds what is already on the phone.
  Future<void> _look() async {
    final memory = await _memoryKb();
    tooSmall = memory != null && memory < _neededMemoryKb;
    final dir = await folder;
    for (final m in PhoneModel.values) {
      try {
        final file = await _manager.get(_source(m).cacheKey, cacheDirectory: dir);
        if (file != null && await File(file.filePath).length() == m.bytes) _files[m] = file.filePath;
      } on Exception {
        // Treated as missing, so the user can download it again.
      }
    }
    known = true;
    _notify();
  }

  @override
  Future<void> download(List<PhoneModel> models) async {
    if (progress != null) return;
    progress = 0;
    problem = null;
    broken = null;
    _notify();
    final cancel = _cancel = ModelDownloadCancelToken();
    try {
      final dir = await folder;
      final missing = [...models.where((m) => !has(m))];
      final total = missing.fold(0, (sum, m) => sum + m.bytes);
      await _checkSpace(dir, total - startedBytes(Directory(dir)));
      var before = 0;
      for (final m in missing) {
        final file = await _manager.ensureModel(
          _source(m),
          options: ModelLoadOptions(cacheDirectory: dir, sha256: m.sha256, cancelToken: cancel),
          onProgress: (p) {
            final now = (before + p.receivedBytes) / total;
            if (now - progress! < 0.002) return; // not a new picture for every piece
            progress = now;
            _notify();
          },
        );
        _files[m] = file.filePath;
        before += m.bytes;
      }
    } on ApiException catch (e) {
      problem = e.message;
    } on Exception {
      if (!cancel.isCancelled) {
        problem = 'The download stopped. Check your internet and free storage, then try again.';
        broken = models;
      }
    }
    _cancel = null;
    progress = null;
    _notify();
  }

  Future<void> _checkSpace(String dir, int bytes) async {
    await Directory(dir).create(recursive: true);
    final ProcessResult result;
    try {
      result = await Process.run('df', ['-k', dir]);
    } on ProcessException {
      return;
    }
    final free = int.tryParse(
      '${result.stdout}'.trim().split('\n').last.split(RegExp(r'\s+')).elementAtOrNull(3) ?? '',
    );
    if (free != null && free * 1024 < bytes + _spareBytes) {
      final gb = ((bytes + _spareBytes) / 1e9).toStringAsFixed(1);
      throw ApiException('no_space', 'Not enough free storage. The AI needs $gb GB more.');
    }
  }

  @override
  void cancelDownload() => _cancel?.cancel();

  Future<LlamaEngine> _engine(PhoneModel m) async {
    if (_disposed) throw const ApiException('closed', 'The app was closed.');
    final path = _files[m];
    if (path == null) throw const ApiException('needs_download', 'Download the AI for this phone first.');
    try {
      return await (_engines[m] ??= load(
        path,
        ModelParams(
          contextSize: m == PhoneModel.search ? searchTokens : _contextTokens,
          // The library's own step is 512. A passage full of numbers is longer.
          batchSize: m == PhoneModel.search ? searchTokens : 0,
          microBatchSize: m == PhoneModel.search ? searchTokens : 0,
          device: ComputeDevice.cpu,
        ),
      ));
    } on Exception {
      unawaited(_engines.remove(m)); // so the next question can try again
      throw const ApiException('phone_ai_failed', 'The AI could not start. Close other apps and try again.');
    }
  }

  Future<List<double>> _embed(String text) async {
    final leave = await _turns[PhoneModel.search]!.enter();
    try {
      return await (await _engine(PhoneModel.search)).embed(text);
    } on LlamaException {
      throw const ApiException('phone_ai_failed', 'The AI on this phone had a problem. Try again.');
    } finally {
      leave();
    }
  }

  // The words that this model was trained with.
  @override
  Future<List<double>> embedQuestion(String question) => _embed('task: search result | query: $question');
  @override
  Future<List<double>> embedPassage(String? heading, String text) =>
      _embed('title: ${heading ?? 'none'} | text: $text');

  @override
  Stream<String> write(String rules, List<Turn> messages, {int maxTokens = 700}) {
    var cancelled = false;
    LlamaEngine? working;
    late final StreamController<String> out;
    Future<void> run() async {
      final leave = await _turns[PhoneModel.answers]!.enter();
      try {
        if (cancelled) return;
        final engine = await _engine(PhoneModel.answers);
        if (cancelled) return;
        working = engine;
        final chunks = engine.create(
          [
            LlamaChatMessage.fromText(role: LlamaChatRole.system, text: rules),
            for (final m in messages)
              LlamaChatMessage.fromText(
                role: m.mine ? LlamaChatRole.user : LlamaChatRole.assistant,
                text: withoutSigns(m.text),
              ),
          ],
          params: GenerationParams(maxTokens: maxTokens, temp: 0),
          enableThinking: false,
        );
        await for (final chunk in chunks) {
          if (!cancelled && chunk.text.isNotEmpty) out.add(chunk.text);
        }
      } on ApiException catch (e) {
        if (!cancelled) out.addError(e);
      } catch (_) {
        if (!cancelled) {
          out.addError(
            const ApiException('phone_ai_failed', 'The AI on this phone had a problem. Try again.'),
          );
        }
      } finally {
        working = null;
        leave();
        unawaited(out.close());
      }
    }

    out = StreamController(
      onListen: () => unawaited(run()),
      // A normal cancel would wait for the next word. While the AI still reads, that takes many seconds.
      onCancel: () {
        cancelled = true;
        working?.cancelGeneration();
      },
    );
    return out.stream;
  }

  @override
  Future<void> release() => Future.wait([
    for (final m in [..._engines.keys]) _close(m),
  ]);

  Future<void> _close(PhoneModel m) async {
    final leave = await _turns[m]!.enter(); // closing it in the middle of its work could crash the app
    try {
      await (await _engines.remove(m))?.dispose();
    } catch (_) {
      // It never started, so there is nothing to close.
    } finally {
      leave();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    cancelDownload();
    unawaited(release());
    super.dispose();
  }
}
