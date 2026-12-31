import 'dart:async';
import 'dart:io';

import 'package:linemark/Providers/phone_ai.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';

/// Stands in for the 3 GB: it works until [work] ends, and notes what happens.
class _Engine implements LlamaEngine {
  _Engine(this.log, this.work);
  final List<String> log;
  final Future<void> work;

  @override
  dynamic noSuchMethod(Invocation i) => switch (i.memberName) {
    #embed => _embed(),
    #dispose => _dispose(),
    _ => super.noSuchMethod(i),
  };

  Future<List<double>> _embed() async {
    log.add('start');
    await work;
    log.add('end');
    return [1];
  }

  Future<void> _dispose() async => log.add('closed');
}

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync());
  tearDown(() => folder.deleteSync(recursive: true));
  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 30));

  group('memory', () {
    late List<String> log;
    late Completer<void> work;
    late LlamaPhoneAi ai;
    setUp(() {
      log = [];
      work = Completer();
      ai = LlamaPhoneAi(
        Future.value(folder.path),
        files: {PhoneModel.search: 'search.gguf'},
        load: (path, params) async {
          log.add('load');
          return _Engine(log, work.future);
        },
      );
    });

    test('is given back after the current work, never in the middle of it', () async {
      final answer = ai.embedQuestion('a');
      await settle();
      final released = ai.release();
      await settle();
      expect(log, ['load', 'start']);
      work.complete();
      await (answer, released).wait;
      expect(log, ['load', 'start', 'end', 'closed']);
    });

    test('a question asked while it closes loads the AI again', () async {
      work.complete();
      await ai.embedQuestion('a');
      final released = ai.release();
      final answer = ai.embedQuestion('b');
      expect(await answer, [1]);
      await released;
      expect(log, ['load', 'start', 'end', 'closed', 'load', 'start', 'end']);
    });

    test('is given back at sign-out, also when release is still running', () async {
      final answer = ai.embedQuestion('a');
      await settle();
      final released = ai.release();
      ai.dispose();
      work.complete();
      await (answer, released).wait;
      await settle();
      expect(log.where((l) => l == 'closed').length, 1);
    });
  });

  group('download', () {
    test('that breaks by itself is remembered', () async {
      final ai = LlamaPhoneAi(Future.value(folder.path), host: 'http://127.0.0.1:1');
      await ai.download([PhoneModel.search]);
      expect(ai.broken, [PhoneModel.search]);
      expect((ai.problem != null, ai.progress), (true, null));
    });

    test('that the user cancelled is not', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final asked = Completer<void>();
      server.listen((_) => asked.isCompleted ? null : asked.complete()); // it never answers
      final ai = LlamaPhoneAi(Future.value(folder.path), host: 'http://127.0.0.1:${server.port}');
      final download = ai.download([PhoneModel.search]);
      await asked.future;
      ai.cancelDownload();
      await server.close(force: true);
      await download;
      expect((ai.broken, ai.problem, ai.progress), (null, null, null));
    });
  });
}
