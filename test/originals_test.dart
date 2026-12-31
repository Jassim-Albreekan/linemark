import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:linemark/Providers/api_exception.dart';
import 'package:linemark/Providers/documents.dart';
import 'package:linemark/Providers/originals.dart';
import 'package:linemark/rag/split.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  final pdf = smallPdf(['The tower crane may lift eight tons at most.']);

  group('Originals', () {
    late Directory folder;
    late Originals files;
    setUp(() {
      folder = Directory('${Directory.systemTemp.createTempSync('files').path}/originals');
      files = Originals(Future.value(folder));
    });

    test('keeps, finds and deletes files', () async {
      expect(await files.path('a'), null);
      await files.keep('a', pdf);
      await files.keep('b', pdf);
      await files.keep('c', pdf);
      expect(File((await files.path('a'))!).readAsBytesSync(), pdf);
      await files.delete('a');
      await files.delete('a');
      expect(await files.path('a'), null);
      await files.keepOnly({'c'});
      expect(await files.path('b'), null);
      expect(await files.path('c'), isNotNull);
      await files.clear();
      expect(folder.existsSync(), false);
      expect(await files.path('c'), null);
    });

    test('the lines that were read from a photo stay with it', () async {
      final rows = [
        (text: 'السعر 21 ريالًا', words: [for (var i = 0; i < 3; i++) Rect.fromLTWH(.1 * i, .25, .1, .05)]),
      ];
      await files.keep('a', pdf, read: {2: rows});
      expect((await files.read('a', 2))!.single.text, rows.single.text);
      expect((await files.read('a', 2))!.single.words[2].left, closeTo(.2, 1e-4));
      expect(await files.read('a', 1), null);
      await files.keep('b', pdf);
      expect(await files.read('b', 1), null);
      await files.delete('a');
      expect(folder.listSync(), hasLength(1));
    });
  });

  group('documents', () {
    late FakeWorld world;
    setUp(() => world = FakeWorld());
    tearDown(() => world.dispose());
    Future<void> done() async {
      do {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      } while (world.documents.documents?.any((d) => d.isWorking) ?? true);
    }

    test('the PDF is kept, and goes with the document', () async {
      final id = await world.documents.upload('crane.pdf', pdf);
      await done();
      expect(await world.originals.path(id), isNotNull);
      await world.documents.delete(id);
      expect(await world.originals.path(id), null);
    });

    test('a Word or text file has no pages, so it is not kept', () async {
      final id = await world.documents.upload('a.txt', utf8.encode('Hello world.'));
      await done();
      expect(await world.originals.path(id), null);
    });

    test(
      'a file that failed stays until it is deleted. Deleted while it was read, it leaves nothing',
      () async {
        world.phone.failWith = StateError('broken');
        final id = await world.documents.upload('crane.pdf', pdf);
        await done();
        expect(world.documents.documents!.single.status, 'failed');
        expect(await world.originals.path(id), isNotNull, reason: 'it can be tried again');
        await world.documents.delete(id);
        expect(await world.originals.path(id), null);
        final again = await world.documents.upload('crane.pdf', pdf);
        await world.documents.delete(again);
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(await world.originals.path(again), null);
      },
    );

    test('what is still needed goes away only when the document is really saved', () async {
      final read = {
        1: readPage(['Hello world']),
      };
      final scan = smallPdf([]);
      world.db.refuses = true;
      await world.documents.upload('scan.pdf', scan, read: read, paper: true);
      await done();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(await world.originals.waiting(), hasLength(1));
      // Firestore shows a new document at once, and takes it away when the server refuses it.
      final id = (await world.originals.waiting()).keys.single;
      await world.addDocument(id, 'scan.pdf');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      await world.db.collection('users').doc('u1').collection('documents').doc(id).delete();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(await world.originals.path(id), isNotNull, reason: 'nobody else has these photos');
      expect(await world.originals.waiting(), hasLength(1));
      world.db.refuses = false;
      await world.documents.upload('scan.pdf', scan, read: read, paper: true);
      await done();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(await world.originals.waiting(), isEmpty);
    });

    test('a file that is still read at the sign-out is not kept', () async {
      final documents = DocumentsController(
        db: world.db,
        uid: 'u1',
        ai: world.phone,
        originals: world.originals,
      );
      final id = documents.upload('crane.pdf', pdf);
      documents.dispose();
      final name = await id;
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(await world.originals.path(name), null);
    });

    test('a full phone does not stop the document', () async {
      world.originals.failure = const FileSystemException('full');
      await world.documents.upload('crane.pdf', pdf);
      await done();
      expect(world.documents.ready, hasLength(1));
    });

    test('files of documents that were deleted on another phone go away', () async {
      await world.addDocument('d1', 'a.pdf');
      await world.originals.keep('d1', pdf);
      await world.originals.keep('gone', pdf);
      world.documents.documents;
      await done();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(await world.originals.path('gone'), null);
      expect(await world.originals.path('d1'), isNotNull);
    });

    test('the file can be chosen again, but only the same one', () async {
      final id = await world.documents.upload('crane.pdf', pdf);
      await done();
      await world.originals.clear();
      await expectLater(
        world.documents.attach(id, Uint8List.fromList([...pdf, 32])),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'other_file')),
      );
      expect(await world.originals.path(id), null);
      await world.documents.attach(id, pdf);
      expect(await world.originals.path(id), isNotNull);
    });

    test('a sentence with an open place is still known after loading', () async {
      await world.addDocument('d1', 'scan.pdf', open: {1});
      await done();
      final passage = await world.documents.passageOf('d1/0');
      expect(passage.open, {1});
      expect(await world.documents.passage('d1/0'), passage.content);
      expect(Passage(['a'], [1], null).open, isEmpty);
    });
  });
}
