import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:linemark/Providers/api_exception.dart';
import 'package:linemark/Providers/documents.dart';
import 'package:linemark/Providers/phone_ai.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

Uint8List bytes(String text) => Uint8List.fromList(utf8.encode(text));

void main() {
  late FakeWorld world;
  late DocumentsController documents;

  setUp(() {
    world = FakeWorld();
    documents = world.documents;
  });
  tearDown(() => world.dispose());

  Future<void> done() async {
    do {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    } while (documents.documents?.any((d) => d.isWorking) ?? true);
  }

  Matcher refuses(String code) => throwsA(isA<ApiException>().having((e) => e.code, 'code', code));

  test('a large document is saved in parts, and another phone can read and search it', () async {
    final text = [
      for (var i = 0; i < 130; i++)
        '# Chapter $i\n\n${'The secret number of chapter$i is ${i * 7}. ' * 25}\n',
    ].join('\n');
    await documents.upload('book.md', bytes(text));
    await done();
    final d = documents.ready.single;
    expect((d.fileName, d.parts), ('book.md', 2));

    final other = DocumentsController(db: world.db, uid: 'u1', ai: world.phone, originals: world.originals);
    addTearDown(other.dispose);
    final hits = await other.search('secret number of chapter125', const []);
    expect(hits, hasLength(6));
    expect(hits.first.passage.content, contains('chapter125 is 875'));
    expect(hits.first.passage.heading, 'Chapter 125');
    expect(await other.passage(hits.first.id), hits.first.passage.content);
  });

  test('the same file is not added twice, also under another name', () async {
    await documents.upload('a.txt', bytes('Hello world.'));
    await expectLater(documents.upload('b.txt', bytes('Hello world.')), refuses('already_added'));
    await done();
    await expectLater(documents.upload('b.txt', bytes('Hello world.')), refuses('already_added'));
    await documents.delete(documents.ready.single.id);
    await done();
    await documents.upload('b.txt', bytes('Hello world.'));
    await done();
    expect(documents.ready.single.fileName, 'b.txt');
  });

  test('limits and unreadable files are explained', () async {
    await expectLater(documents.upload('x.txt', bytes('')), throwsA(isA<ApiException>()));
    expect(documents.uploading, false);
    for (var i = 0; i < DocumentsController.maxDocuments; i++) {
      await world.addDocument('d$i', 'file $i');
    }
    await done();
    await expectLater(documents.upload('x.txt', bytes('Hello world.')), refuses('too_many_documents'));
  });

  test('a document that fails is not saved and can be added again', () async {
    world.phone.failWith = const ApiException('x', 'A problem');
    await documents.upload('a.txt', bytes('Hello world.'));
    await done();
    expect(
      (documents.documents!.single.status, documents.documents!.single.errorMessage),
      ('failed', 'A problem'),
    );
    expect((await world.db.collection('users/u1/documents').get()).docs, isEmpty);
    await documents.upload('a.txt', bytes('Hello world.'));
    await done();
    expect(documents.documents!.single.status, 'ready');
  });

  test('deleting removes every part', () async {
    await world.addDocument('d1', 'HR.pdf');
    await done();
    await documents.delete('d1');
    await done();
    expect(documents.documents, isEmpty);
    expect((await world.db.collection('users/u1/documents/d1/parts').get()).docs, isEmpty);
    await expectLater(documents.passage('d1/0'), refuses('not_found'));
  });

  test('a search uses only the chosen documents, and vectors of another model are ignored', () async {
    await world.addDocument('d1', 'HR.pdf');
    await world.addDocument('d2', 'Old.pdf');
    await world.db.doc('users/u1/documents/d2').update({'embedder': 'another model'});
    await done();
    expect(documents.ready.map((d) => d.id), ['d1']);
    expect(await documents.search('days of annual leave', const ['d2']), isEmpty);
    expect((await documents.search('days of annual leave', const ['d1'])).single.documentName, 'HR.pdf');
    expect(await documents.search('ذهب', const []), isEmpty, reason: 'nothing is similar enough');
  });

  test('packed vectors keep the similarity', () {
    final random = Random(1);
    List<double> vector() => [for (var i = 0; i < 768; i++) random.nextDouble() - 0.5];
    for (var i = 0; i < 20; i++) {
      final a = vector();
      final b = [for (final (j, x) in vector().indexed) x + a[j]];
      double dot(List<double> x, List<double> y) =>
          [for (final (j, v) in x.indexed) v * y[j]].reduce((p, q) => p + q);
      expect(similarity(a, packVector(b)), closeTo(dot(a, b) / sqrt(dot(a, a) * dot(b, b)), 0.003));
    }
  });

  test('missing bytes count only what is not here yet', () {
    world.phone.installed.remove(PhoneModel.search);
    expect(missingBytes(world.phone, PhoneModel.values), PhoneModel.search.bytes);
  });

  test('an unexpected error in one file does not block the next one', () async {
    world.phone.failWith = StateError('broken');
    await documents.upload('one.txt', bytes('The first file.'));
    await done();
    expect(documents.documents!.single.status, 'failed');
    await documents.upload('two.txt', bytes('The second file.'));
    await done();
    expect(documents.ready.single.fileName, 'two.txt');
  });

  test('a started download needs space only for the rest', () {
    final dir = Directory.systemTemp.createTempSync('aia');
    addTearDown(() => dir.deleteSync(recursive: true));
    expect(startedBytes(Directory('${dir.path}/none')), 0);
    File('${dir.path}/a/b.gguf.1.part')
      ..createSync(recursive: true)
      ..writeAsBytesSync(List.filled(700, 0));
    File('${dir.path}/a/c.gguf').writeAsBytesSync(List.filled(50, 0));
    expect(startedBytes(dir), 700);
  });
}
