import 'package:linemark/Providers/app_life.dart';
import 'package:linemark/Providers/phone_ai.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  late FakePhoneAi phone;
  late FakeVoice voice;
  late bool busy;
  late DateTime now;

  setUp(() {
    phone = FakePhoneAi();
    voice = FakeVoice();
    busy = false;
    now = DateTime(2026);
  });

  AppLife start(WidgetTester tester) {
    final life = AppLife(phone: phone, voice: voice, isBusy: () => busy, now: () => now);
    addTearDown(() => comeBack(tester)); // the last one added runs first
    addTearDown(life.dispose);
    return life;
  }

  testWidgets('the AI is closed 30 seconds after the user left', (tester) async {
    start(tester);
    leave(tester);
    await tester.pump(const Duration(seconds: 29));
    expect(phone.released, 0);
    await tester.pump(const Duration(seconds: 2));
    expect(phone.released, 1);
    await tester.pump(const Duration(minutes: 2));
    expect(phone.released, 1);
  });

  testWidgets('a short look at another app closes nothing', (tester) async {
    start(tester);
    leave(tester);
    await tester.pump(const Duration(seconds: 10));
    comeBack(tester);
    await tester.pump(const Duration(seconds: 60));
    expect(phone.released, 0);
  });

  testWidgets('a running answer is finished first', (tester) async {
    start(tester);
    busy = true;
    leave(tester);
    await tester.pump(const Duration(seconds: 45));
    busy = false;
    await tester.pump(const Duration(seconds: 1));
    expect(phone.released, 0);
    await tester.pump(const Duration(seconds: 15));
    expect(phone.released, 1);
  });

  testWidgets('leaving stops the microphone and the voice at once', (tester) async {
    start(tester);
    leave(tester);
    expect(voice.quieted, 1);
    comeBack(tester); // a test must not end with a running timer
  });

  testWidgets('a download that broke while the app was away goes on', (tester) async {
    start(tester);
    leave(tester);
    phone.broken = [PhoneModel.answers];
    comeBack(tester);
    expect(phone.downloads, [
      [PhoneModel.answers],
    ]);
  });

  testWidgets('hours later a broken download waits for a tap, it could cost mobile data', (tester) async {
    start(tester);
    leave(tester);
    phone.broken = [PhoneModel.answers];
    now = now.add(const Duration(hours: 2));
    comeBack(tester);
    expect(phone.downloads, isEmpty);
  });

  testWidgets('a cancelled download stays cancelled', (tester) async {
    start(tester);
    leave(tester);
    comeBack(tester);
    expect(phone.downloads, isEmpty);
  });

  testWidgets('nothing happens after dispose', (tester) async {
    final life = AppLife(phone: phone, voice: voice, isBusy: () => busy);
    leave(tester);
    life.dispose();
    phone.broken = [PhoneModel.answers];
    await tester.pump(const Duration(minutes: 1));
    comeBack(tester);
    expect((phone.released, phone.downloads.length), (0, 0));
  });
}
