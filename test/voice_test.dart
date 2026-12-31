import 'dart:async';

import 'package:linemark/Providers/voice.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late Voice voice;
  late List<Completer<int>> readings;
  late List<String> read;
  late Map<String, dynamic> listenOptions;

  setUp(() {
    readings = [];
    read = [];
    // Android answers "speak" when the reading ends, and "stop" ends a running one.
    messenger.setMockMethodCallHandler(const MethodChannel('flutter_tts'), (call) {
      if (call.method == 'speak') {
        final a = call.arguments;
        read.add((a is Map ? a['text'] : a) as String);
        return (readings..add(Completer())).last.future;
      }
      if (call.method == 'stop') readings.where((r) => !r.isCompleted).forEach((r) => r.complete(0));
      return Future.value(1);
    });
    messenger.setMockMethodCallHandler(const MethodChannel('plugin.csdcorp.com/speech_to_text'), (
      call,
    ) async {
      if (call.method == 'listen') listenOptions = Map.from(call.arguments as Map);
      return call.method == 'locales' ? <String>[] : true;
    });
    voice = Voice();
  });

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 10));

  test('the button is back when the reading ends by itself', () async {
    unawaited(voice.speak('a', 'Hello'));
    await settle();
    expect(voice.speakingId, 'a');
    readings.single.complete(1);
    await settle();
    expect(voice.speakingId, null);
  });

  test('stop, then play again: the end of the first reading does not hide the second one', () async {
    unawaited(voice.speak('a', 'Hello'));
    await settle();
    unawaited(voice.stopSpeaking());
    expect(voice.speakingId, null);
    unawaited(voice.speak('a', 'Hello'));
    await settle();
    expect((voice.speakingId, readings.length), ('a', 2));
  });

  test('stopped before it began: nothing is read', () async {
    unawaited(voice.speak('a', 'Hello'));
    await voice.stopSpeaking();
    await settle();
    expect((voice.speakingId, readings.length), (null, 0));
  });

  test('a problem of the voice brings the button back', () async {
    unawaited(voice.speak('a', 'Hello'));
    await settle();
    // Android only reports the problem. The call itself never ends.
    const codec = StandardMethodCodec();
    await messenger.handlePlatformMessage(
      'flutter_tts',
      codec.encodeMethodCall(const MethodCall('speak.onError', 'Error from TextToSpeech')),
      (_) {},
    );
    await settle();
    expect(voice.speakingId, null);
  });

  test('a long answer is read in parts, because Android refuses more than 4000 letters', () async {
    final text = 'This is a sentence with a few words. ' * 250;
    unawaited(voice.speak('a', text));
    for (var i = 0; i < 4; i++) {
      await settle();
      if (!readings.last.isCompleted) readings.last.complete(1);
    }
    await settle();
    expect(read.length, 4);
    expect(read.every((t) => t.length < 4000 && t.endsWith('.')), true);
    expect(read.join(' '), text.trim());
    expect(voice.speakingId, null);
  });

  test('stop also ends the parts that are not read yet', () async {
    unawaited(voice.speak('a', 'word ' * 2000));
    await settle();
    await voice.stopSpeaking();
    await settle();
    expect(read.length, 1);
  });

  test('a phone without a voice gets its button back', () async {
    messenger.setMockMethodCallHandler(
      const MethodChannel('flutter_tts'),
      (call) async => call.method == 'speak' ? throw PlatformException(code: 'x') : 1,
    );
    await voice.speak('a', 'Hello');
    expect(voice.speakingId, null);
  });

  test('nothing happens when the reading ends after sign-out', () async {
    unawaited(voice.speak('a', 'Hello'));
    await settle();
    voice.dispose();
    await settle();
  });

  // Android sends about -2 to 10, an iPhone about -50 to 0.
  for (final (phone, silence, loud) in [('Android', -2.0, 10.0), ('an iPhone', -50.0, -5.0)]) {
    test('the sound level of $phone goes from 0 to 1', () async {
      Future<void> say(String method, Object value) => messenger.handlePlatformMessage(
        'plugin.csdcorp.com/speech_to_text',
        const StandardMethodCodec().encodeMethodCall(MethodCall(method, value)),
        (_) {},
      );
      await voice.listen(onWords: (_, _) {});
      await say('notifyStatus', 'listening');
      await say('soundLevelChange', silence);
      expect(voice.level.value, 0);
      await say('soundLevelChange', silence + .5);
      expect(voice.level.value, lessThan(.15), reason: 'a quiet room stays quiet');
      await say('soundLevelChange', loud);
      expect(voice.level.value, 1);
      await say('soundLevelChange', (silence + loud) / 2);
      expect(voice.level.value, .5);
      await say('notifyStatus', 'notListening');
      expect(voice.level.value, 0);
    });
  }

  test('the microphone listens in the language of the phone', () async {
    await voice.listen(onWords: (_, _) {});
    expect(listenOptions['localeId'], null);
  });
}
