import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linemark/Providers/phone_ai.dart';

import '../integration_test/measure_answers.dart' show measure;

/// Asks the real AI of the app on a computer. README.md has the command.
void main() {
  final from = Platform.environment;
  final folder = from['LINEMARK_AI'], file = from['QUESTIONS'] ?? 'languages.jsonl', split = from['SPLIT'];

  test(
    'the answers of the AI',
    () async {
      final ai = LlamaPhoneAi(
        Future.value(folder),
        files: {for (final m in PhoneModel.values) m: '$folder/${m.path.split('/').last}'},
      );
      final questions = [
        for (final line in File('eval/$file').readAsLinesSync()) jsonDecode(line) as Map<String, dynamic>,
      ];
      final golden = jsonDecode(File('test/golden/passages.json').readAsStringSync()) as Map<String, dynamic>;
      await measure(ai, golden, questions.where((q) => split == null || q['split'] == split), debugPrint);
      await ai.release();
    },
    timeout: Timeout.none,
    skip: folder == null ? 'Needs LINEMARK_AI' : false,
  );
}
