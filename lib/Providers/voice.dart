import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'text_direction.dart';

/// Android refuses to read more than 4000 letters at once, so a long answer is cut after a sentence.
List<String> readingParts(String text, {int most = 3000}) {
  final parts = <String>[];
  var rest = text.trim();
  while (rest.length > most) {
    var cut = rest.lastIndexOf(RegExp(r'[.!?؟]\s|\n'), most - 1);
    if (cut <= 0) cut = rest.lastIndexOf(' ', most - 1);
    cut = cut <= 0 ? most : cut + 1;
    parts.add(rest.substring(0, cut).trim());
    rest = rest.substring(cut).trim();
  }
  return [...parts, if (rest.isNotEmpty) rest];
}

/// The microphone and the speaker.
class Voice extends ChangeNotifier {
  Voice() {
    // After a problem the plugin never ends the call in speak().
    _tts.setErrorHandler((_) => _setSpeaking(null));
  }

  final _speech = SpeechToText();
  final _tts = FlutterTts();

  bool listening = false;

  /// How loud it is while the phone listens, from 0 to 1.
  ///
  /// Every phone counts in its own way, so this compares with the quietest and the loudest moment so far.
  final level = ValueNotifier<double>(0);
  double _quietest = double.infinity, _loudest = double.negativeInfinity;

  void _hear(double sound) {
    _quietest = min(_quietest, sound);
    _loudest = max(_loudest, sound);
    level.value = (sound - _quietest) / max(_loudest - _quietest, 6); // 6, so that a quiet room stays quiet
  }

  /// The message that is read aloud now.
  String? speakingId;
  int _reading = 0; // the end of an older reading is ignored

  void _setSpeaking(String? id) {
    _reading++;
    if (speakingId == id) return;
    speakingId = id;
    notifyListeners();
  }

  void _setListening(bool value) {
    if (listening == value) return;
    listening = value;
    if (!value) level.value = 0;
    notifyListeners();
  }

  /// The best of the [ids] for a language, such as `ar_EG`: the one of the [phone], or the first.
  static String? voiceFor(String? language, List<String> ids, String? phone) {
    bool fits(String id) => id.split(RegExp('[-_]')).first == language;
    return phone != null && fits(phone) ? phone : ids.where(fits).firstOrNull;
  }

  /// Listens until a pause, in the [language] of the app if the phone can, or in its own. Returns false if the phone has no speech service or no permission.
  Future<bool> listen({required void Function(String words, bool isFinal) onWords, String? language}) async {
    await stopSpeaking();
    try {
      final ready = await _speech.initialize();
      // Set here, because the plugin ignores new listeners in initialize() after the first sign-in.
      _speech.statusListener = (status) => _setListening(status == SpeechToText.listeningStatus);
      _speech.errorListener = (_) => _setListening(false);
      if (!ready) return false;
      _quietest = double.infinity;
      _loudest = double.negativeInfinity;
      final ids = [for (final l in await _speech.locales()) l.localeId];
      final id = voiceFor(language, ids, (await _speech.systemLocale())?.localeId);
      await _speech.listen(
        onResult: (r) => onWords(r.recognizedWords, r.finalResult),
        onSoundLevelChange: _hear,
        listenOptions: SpeechListenOptions(
          listenFor: const Duration(seconds: 40),
          pauseFor: const Duration(seconds: 5),
          localeId: id,
        ),
      );
      return true;
    } on Exception {
      _setListening(false);
      return false;
    }
  }

  Future<void> stopListening() => _speech.stop();

  /// Reads a message aloud, until the end or until [stopSpeaking].
  Future<void> speak(String id, String text) async {
    _setSpeaking(id);
    final reading = _reading;
    try {
      await _tts.stop();
      await _tts.awaitSpeakCompletion(true);
      await _tts.setLanguage(isRtl(text) ? 'ar' : 'en-US');
      for (final part in readingParts(withoutCitationMarks(text))) {
        if (reading != _reading) return;
        await _tts.speak(part);
      }
    } on Exception {
      // This phone cannot read aloud.
    }
    if (reading == _reading) _setSpeaking(null);
  }

  Future<void> stopSpeaking() async {
    _setSpeaking(null);
    await _tts.stop();
  }

  /// For when the user leaves the app. What was heard so far stays in the text box, but is not sent.
  Future<void> quiet() async {
    await _speech.cancel();
    _setListening(false);
    await stopSpeaking();
  }

  @override
  void dispose() {
    _reading++;
    speakingId = null;
    _speech.statusListener = null;
    _speech.errorListener = null;
    _speech.cancel();
    _tts.stop();
    level.dispose();
    super.dispose();
  }
}
