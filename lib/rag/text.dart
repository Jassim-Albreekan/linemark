import 'dart:convert';

import 'package:unorm_dart/unorm_dart.dart' as unorm;

// The same rules as backend/app/ingestion/normalize.py.

/// Arabic letters saved as shapes ("presentation forms"), and Latin ligatures such as "fi".
final _shapes = RegExp('[\uFB00-\uFB06\uFB50-\uFDFF\uFE70-\uFEFC]');

/// Control characters, soft hyphen, zero-width characters and direction marks: invisible, and bad for matching.
final _invisible = RegExp(
  r'[\x00-\x08\x0b-\x1f\x7f\u00ad\u061c\u200b-\u200f\u202a-\u202e\u2060-\u2069\ufeff\ufffe\uffff]'
  r'|\udb40[\udc00-\udc7f]', // letters nobody can see, but an AI can read
);
final _marksAndTatweel = RegExp(r'[\u0610-\u061a\u064b-\u065f\u0670\u06d6-\u06ed\u0640]');
final _innerHyphen = RegExp(r'(?<=[\p{L}\p{N}_])-(?=[\p{L}\p{N}_])', unicode: true);
final _arabic = RegExp(r'[\u0620-\u064a]');
final _latin = RegExp('[A-Za-z]');
final _letter = RegExp(r'\p{L}', unicode: true);
final _spaces = RegExp(r'\s+');

final _sameLetter = {
  for (final (i, c) in 'أإآٱى'.split('').indexed) c: i < 4 ? 'ا' : 'ي',
  for (var i = 0; i < 10; i++) ...{'٠١٢٣٤٥٦٧٨٩'[i]: '$i', '۰۱۲۳۴۵۶۷۸۹'[i]: '$i'},
  '٫': '.',
  '٬': ',',
};
final _toReplace = RegExp('[${_sameLetter.keys.join()}]');

/// What the reader sees, without broken or invisible characters.
String displayText(String text) {
  // Half of an emoji cannot be saved. This replaces a lone one.
  text = utf8.decode(utf8.encode(text), allowMalformed: true);
  // Not NFKC on everything: that would turn "m²" into "m2".
  text = text.replaceAllMapped(_shapes, (m) => unorm.nfkc(m[0]!));
  return unorm.nfc(text).replaceAll(_invisible, '');
}

/// Different spellings of the same word become equal.
String searchText(String text) => unorm
    .nfkc(text)
    .replaceAll(_invisible, '')
    .replaceAll(_marksAndTatweel, '')
    .replaceAllMapped(_toReplace, (m) => _sameLetter[m[0]]!)
    .replaceAll(_innerHyphen, ' ');

/// `ar`, `en` or `other`.
String languageOf(String text) {
  final arabic = _arabic.allMatches(text).length, latin = _latin.allMatches(text).length;
  final letters = _letter.allMatches(text).length;
  if (letters == 0 || (arabic + latin) * 2 < letters) return 'other';
  return arabic > latin ? 'ar' : 'en';
}

final _otherArabic = RegExp(r'[\u066e-\u06d3\u06fa-\u06ff\u0750-\u077f]'); // of Persian, Urdu and others
final _words = RegExp(r"[\p{L}']+", unicode: true);

/// Small English words. Without "to", "for", "i" and "we", which are words in many other languages too.
final _english = {
  ...'what how when where which who why the does did are is can should my and with many much long this that you'
      .split(' '),
};

/// `Arabic` or `English`. Null when it could be another language: French has the same letters as English, and Persian
/// nearly those of Arabic. A question can hold a name in the other language, so its first letter counts.
String? sureLanguage(String text) {
  if (_startsArabic(text)) {
    final arabic = languageOf(text) == 'ar' || _arabicStart.hasMatch(text);
    return arabic && !_otherArabic.hasMatch(text) ? 'Arabic' : null;
  }
  final words = [for (final m in _words.allMatches(text.toLowerCase())) m[0]!];
  final english = words.where(_english.contains).length;
  return english > 1 && english * 3 >= words.length ? 'English' : null;
}

/// An Arabic question can be about a long English title.
final _arabicStart = RegExp(r'^\P{L}*(?:ما|ماذا|هل|كم|كيف|متى|أين|لماذا|اشرح|لخص) ', unicode: true);

bool _startsArabic(String text) => _arabic.hasMatch(_letter.firstMatch(text)?[0] ?? '');

final _arabicWords = RegExp(r'\p{Script=Arabic}+', unicode: true);
final _smallLatinWord = RegExp(r'(?<!\p{L})[a-z]{2,}', unicode: true);

/// The part of a [question] that shows its language: without the Arabic name of a document in a French question.
String languageSample(String question) {
  if (_startsArabic(question) && languageOf(question) == 'ar') return question;
  final rest = squeeze(question.replaceAll(_arabicWords, ''));
  return _smallLatinWord.hasMatch(rest) ? rest : question;
}

/// A file name or the title of a web page: from a stranger, so without anything that is not visible.
String cleanName(String name) {
  final clean = squeeze(displayText(name));
  if (clean.isEmpty) return 'Document';
  return clean.length > 200 ? displayText(clean.substring(clean.length - 200)) : clean;
}

/// One space between words, none around them.
String squeeze(String text) => text.trim().replaceAll(_spaces, ' ');
