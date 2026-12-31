import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import '../rag/pages.dart';

/// The files of the documents, so that their pages can be shown. They are only on this phone, never in Firebase.
class Originals {
  Originals(this._folder);

  final Future<Directory> _folder;

  /// One after the other: a file can be deleted while it is still being written.
  Future<void> _last = Future.value();

  Future<T> _next<T>(Future<T> Function(String folder) work) {
    final result = _last.then((_) async => work((await _folder).path));
    _last = result.then((_) {}, onError: (_) {});
    return result;
  }

  static File _pdf(String folder, String id) => File('$folder/$id.pdf');
  static File _scan(String folder, String id) => File('$folder/$id.scan');
  static File _lines(String folder, String id) => File('$folder/$id.json');
  static File _todo(String folder, String id) => File('$folder/$id.todo');

  /// Keeps a [pdf]. For a scan, [read] has the lines of each page, because the file itself has only pictures.
  /// [paper] says that nobody has this file but us. [todo] is what is still needed to finish the document, see [waiting].
  Future<void> keep(
    String id,
    Uint8List pdf, {
    Map<int, List<Printed>> read = const {},
    bool paper = false,
    String? todo,
  }) => _next((folder) async {
    await Directory(folder).create(recursive: true);
    if (paper) await _scan(folder, id).create();
    if (read.isNotEmpty) {
      await _lines(folder, id).writeAsString(
        jsonEncode({
          for (final MapEntry(key: page, value: rows) in read.entries)
            '$page': [
              for (final row in rows)
                [
                  row.text,
                  for (final b in row.words)
                    for (final x in [b.left, b.top, b.right, b.bottom]) double.parse(x.toStringAsFixed(5)),
                ],
            ],
        }),
      );
    }
    // Under its real name only when it is complete.
    final part = await File('$folder/$id.part').writeAsBytes(pdf);
    await part.rename(_pdf(folder, id).path);
    if (todo != null) {
      final part = await File('$folder/$id.part').writeAsString(todo);
      await part.rename(_todo(folder, id).path);
    }
  });

  /// The documents that were not finished when the app was closed.
  Future<Map<String, String>> waiting() => _next(
    (folder) async => {
      if (Directory(folder).existsSync())
        for (final file in Directory(folder).listSync().whereType<File>())
          if (file.path.endsWith('.todo'))
            file.uri.pathSegments.last.split('.').first: await file.readAsString(),
    },
  );

  Future<void> finished(String id) => _next((folder) async {
    final file = _todo(folder, id);
    if (file.existsSync()) await file.delete();
  });

  /// Null if the file is not on this phone.
  Future<String?> path(String id) => _next((folder) async {
    final file = _pdf(folder, id);
    return file.existsSync() ? file.path : null;
  });

  /// The lines of a page that was read from a photo.
  Future<List<Printed>?> read(String id, int page) => _next((folder) async {
    final file = _lines(folder, id);
    if (!file.existsSync()) return null;
    final rows = (jsonDecode(await file.readAsString()) as Map<String, dynamic>)['$page'] as List?;
    double at(List<dynamic> row, int i) => (row[i] as num).toDouble();
    return rows
        ?.cast<List<dynamic>>()
        .map(
          (row) => (
            text: row[0] as String,
            words: [
              for (var i = 1; i < row.length; i += 4)
                Rect.fromLTRB(at(row, i), at(row, i + 1), at(row, i + 2), at(row, i + 3)),
            ],
          ),
        )
        .toList();
  });

  Future<void> delete(String id) => _delete((name) => name == id);

  /// Deletes the files of all other documents.
  Future<void> keepOnly(Set<String> ids) => _delete((name) => !ids.contains(name));

  Future<void> _delete(bool Function(String id) which) => _next((folder) async {
    if (!Directory(folder).existsSync()) return;
    await for (final file in Directory(folder).list()) {
      if (which(file.uri.pathSegments.last.split('.').first)) await file.delete();
    }
  });

  /// How many scans with the camera have their photos here, and nowhere else.
  Future<int> scans() => _next(
    (folder) async => Directory(folder).existsSync()
        ? Directory(folder).listSync().where((file) => file.path.endsWith('.scan')).length
        : 0,
  );

  Future<void> clear() => _next((folder) async {
    if (Directory(folder).existsSync()) await Directory(folder).delete(recursive: true);
  });
}

/// Deletes what may be left in the [temporary] folders from the last time: photos and answers, if the app was closed in
/// the middle, and the copies that the share window and the file picker need for some time.
Future<void> clearTemporary(List<Directory> temporary) async {
  for (final folder in temporary) {
    try {
      for (final left in folder.listSync()) {
        final name = left.uri.pathSegments.lastWhere((part) => part.isNotEmpty);
        if (name == 'share_plus' || name == 'file_picker' || name.startsWith('linemark_')) {
          await left.delete(recursive: true);
        }
      }
    } on FileSystemException {
      // Android empties these folders some day.
    }
  }
}
