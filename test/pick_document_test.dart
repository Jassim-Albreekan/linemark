import 'dart:typed_data';

import 'package:linemark/Pages/documents_screen.dart';
import 'package:linemark/Providers/api_exception.dart';
import 'package:linemark/Providers/documents.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';

/// The picker of the phone. It copies the chosen file into the cache folder of the app.
class _Picker extends FilePickerPlatform {
  PlatformFile? file;
  bool copyExists = true;
  Object? problem;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => file;

  @override
  Future<void> clearTemporaryFiles() async {
    if (problem case final p?) throw p;
    copyExists = false;
  }
}

final class _File extends PlatformFile {
  _File(this.picker, this.size);
  final _Picker picker;
  final int size;

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
  @override
  String get name => 'a.txt';
  @override
  Future<int?> length() async => size;
  @override
  Future<Uint8List> readAsBytes() async =>
      picker.copyExists ? Uint8List.fromList([1, 2, 3]) : throw StateError('deleted too early');
}

void main() {
  late _Picker picker;
  setUp(() => FilePickerPlatform.instance = picker = _Picker());

  test('the copy of a picked file is deleted after reading', () async {
    picker.file = _File(picker, 3);
    final file = await pickDocument();
    expect(file!.name, 'a.txt');
    expect(file.bytes, [1, 2, 3]);
    expect(picker.copyExists, false);
  });

  test('the copy of a file that is too large is deleted', () async {
    picker.file = _File(picker, DocumentsController.maxBytes + 1);
    await expectLater(pickDocument(), throwsA(isA<ApiException>()));
    expect(picker.copyExists, false);
  });

  test('an older copy is deleted after a cancel', () async {
    expect(await pickDocument(), null);
    expect(picker.copyExists, false);
  });

  test('a problem while deleting does not lose the file', () async {
    picker
      ..file = _File(picker, 3)
      ..problem = Exception('busy');
    expect((await pickDocument())!.bytes, [1, 2, 3]);
  });
}
