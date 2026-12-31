import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import '../words.dart';

/// The language of the app. Null follows the phone.
class Language extends ValueNotifier<Locale?> {
  Language(this._file) : super(_read(_file));

  static Future<Language> open() async =>
      Language(File('${(await getApplicationSupportDirectory()).path}/language'));

  final File _file;

  static Locale? _read(File file) {
    try {
      final saved = Locale(file.readAsStringSync());
      return L10n.supportedLocales.contains(saved) ? saved : null;
    } on Exception {
      return null; // nothing was chosen yet
    }
  }

  void choose(String code) {
    value = Locale(code);
    try {
      _file.writeAsStringSync(code);
    } on Exception {
      // Then the next start follows the phone again.
    }
  }
}

/// Gives the [Language] to the whole app.
class LanguageScope extends InheritedWidget {
  const LanguageScope({super.key, required this.language, required super.child});

  final Language language;

  static Language? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<LanguageScope>()?.language;

  @override
  bool updateShouldNotify(LanguageScope old) => old.language != language;
}
