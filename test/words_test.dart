import 'dart:convert';
import 'dart:io';

import 'package:linemark/Providers/chats_model.dart';
import 'package:linemark/words.dart';
import 'package:flutter_test/flutter_test.dart';

final _arabicLetter = RegExp('[\u0621-\u064a]');

void main() {
  Map<String, dynamic> texts(String language) =>
      jsonDecode(File('lib/l10n/app_$language.arb').readAsStringSync()) as Map<String, dynamic>;

  test('both languages have the same texts with the same places to fill in', () {
    final en = texts('en'), ar = texts('ar');
    expect(ar.keys.toSet(), en.keys.where((k) => !k.startsWith('@') || k == '@@locale').toSet());
    for (final key in ar.keys.where((k) => !k.startsWith('@'))) {
      expect(ar[key], matches(_arabicLetter), reason: key);
      final places = (en['@$key'] as Map?)?['placeholders'] as Map? ?? const {};
      for (final place in places.keys) {
        expect(ar[key], contains('{$place'), reason: key);
      }
    }
  });

  test('no English text is left in a page or a widget', () {
    final left = <String>[];
    // A text of its own: starts with a capital letter, or has a space between two words.
    final text = RegExp(r"'([A-Z][a-z]+[^'/\\]*|[a-z]+ [a-z]+[^'/\\]*)'");
    const names = {'Google', 'Facebook', 'Readex Pro', 'English'};
    for (final folder in ['lib/Pages', 'lib/Widgets']) {
      for (final file in Directory(folder).listSync().whereType<File>()) {
        for (final (i, line) in file.readAsLinesSync().indexed) {
          final code = line.split('//').first;
          if (code.contains('ApiException(')) continue; // the next test looks at these
          for (final m in text.allMatches(code)) {
            if (!names.contains(m[1])) left.add('${file.path}:${i + 1}: ${m[1]}');
          }
        }
      }
    }
    expect(left, isEmpty);
  });

  test('every message from code without a screen, and from the function, is known in Arabic', () {
    final unknown = <String>[];
    final sentence = RegExp(r"""(['"])([A-Z][a-z]+[^'"\n]*?[a-z.%)]|[A-Z][a-z]+)\1""");
    final files = [
      ...Directory(
        'lib/Providers',
      ).listSync().whereType<File>().where((f) => !f.path.endsWith('secrets.dart')),
      File('lib/rag/read_file.dart'),
      for (final f in ['main', 'answers', 'money', 'problem']) File('functions/$f.py'),
    ];
    final shown = RegExp(
      r'ApiException\(|Problem\(|return (False|True), |text: |=> .This file|"ai_no|note:|problem = ',
    );
    var seen = 0;
    for (final file in files) {
      // A long sentence stands on two lines.
      final code = file.readAsStringSync().replaceAll(RegExp(r"""(['"])\s*\n\s*\1"""), '');
      for (final line in code.split('\n').where(shown.hasMatch)) {
        for (final m in sentence.allMatches(line)) {
          if (m[2]!.contains(r'$') || m[2]!.contains('{') || m[2] == 'Hi') continue;
          seen++;
          if (arabic.say(m[2]!) == arabic.wentWrong && m[2] != english.wentWrong) unknown.add(m[2]!);
        }
      }
    }
    expect(unknown, isEmpty);
    expect(seen, greaterThan(40));
  });

  test('messages with a number', () {
    expect(arabic.say('Available: 1 free question left today'), 'متاح: بقي سؤال مجاني واحد اليوم');
    expect(arabic.say('Available: 42 free questions left today'), 'متاح: بقي 42 سؤالًا مجانيًا اليوم');
    expect(arabic.say(r'Working: about $4.12 left'), r'يعمل: بقي نحو $4.12');
    expect(arabic.say('You have 50 documents. Delete one first.'), contains('50'));
    expect(arabic.say('This file has more than 300 pages.'), contains('300'));
    expect(arabic.say('Needs one download of 3.2 GB'), contains('3.2 GB'));
    expect(arabic.say('Not enough free storage. The AI needs 1.5 GB more.'), contains('1.5'));
  });

  test('an unknown message: English as it is, Arabic a general sentence', () {
    expect(english.say('Something new.'), 'Something new.');
    expect(arabic.say('Something new.'), arabic.wentWrong);
  });

  test('a chat without a name has one in the language of the app', () {
    const fresh = Chats(chatId: 'a', chatTitle: 'New chat', titleSource: 'default');
    const named = Chats(chatId: 'a', chatTitle: 'New chat', titleSource: 'user');
    expect(chatName(fresh, arabic), 'محادثة جديدة');
    expect(chatName(null, arabic), 'محادثة جديدة');
    expect(chatName(named, arabic), 'New chat');
    expect(chatName(fresh, english), 'New chat');
  });
}
