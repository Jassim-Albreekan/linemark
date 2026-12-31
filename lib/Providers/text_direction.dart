import 'package:flutter/widgets.dart';

final _arabic = RegExp(r'[\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFF]');
final _latin = RegExp(r'[A-Za-z]');

/// True if most letters are Arabic. An Arabic sentence that starts with an English product name still
/// counts as Arabic.
bool isRtl(String text) => _arabic.allMatches(text).length > _latin.allMatches(text).length;

TextDirection directionOf(String text) => isRtl(text) ? TextDirection.rtl : TextDirection.ltr;

/// Removes marks like [1], which should not be read aloud.
String withoutCitationMarks(String text) => text.replaceAll(RegExp(r'\s*\[\d+\]'), '');
