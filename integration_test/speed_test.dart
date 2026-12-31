import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' show FrameTiming;

import 'package:linemark/Pages/chat_screen.dart';
import 'package:linemark/Pages/documents_screen.dart';
import 'package:linemark/Pages/pages_screen.dart';
import 'package:linemark/Pages/scan_screen.dart';
import 'package:linemark/Providers/chat_controller.dart';
import 'package:linemark/Providers/language.dart';
import 'package:linemark/Providers/paper_reader.dart';
import 'package:linemark/Providers/phone_ai.dart';
import 'package:linemark/Widgets/chat_drawer.dart';
import 'package:linemark/Widgets/citation_sheet.dart';
import 'package:linemark/Widgets/language_sweep.dart';
import 'package:linemark/Widgets/message_bubble.dart';
import 'package:linemark/Widgets/model_sheet.dart';
import 'package:linemark/rag/answers.dart';
import 'package:linemark/rag/read_file.dart';
import 'package:linemark/theme.dart';
import 'package:linemark/words.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

import '../test/fakes.dart';

const _rounds = 5;

/// Measures only this part: screens, paper or ai.
const _only = String.fromEnvironment('ONLY');

/// Test documents, copied to the phone with adb.
const _files = '/data/local/tmp/linemark';

/// Measures the app on a real phone. Only a profile build counts, and it is started like a normal app, so nothing is
/// uninstalled. docs/PERFORMANCE.md has the commands. The chats are made up; the screens and the AI are the real ones.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized()
    ..framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  final frames = <FrameTiming>[];
  binding.addTimingsCallback(frames.addAll);

  void say(String text) => debugPrint('SPEED $text');
  double ms(Duration d) => d.inMicroseconds / 1000;
  String list(List<double> v) => (v.map((x) => x.toStringAsFixed(v.last < 100 ? 1 : 0)).toList()).join(' ');

  /// The numbers of all rounds, and the middle one.
  void report(String name, List<double> values) {
    final sorted = [...values]..sort();
    say('$name | middle ${sorted[sorted.length ~/ 2].toStringAsFixed(1)} | all ${list(values)}');
  }

  /// Runs [work] five times and tells how many frames were in time: 8.3 ms for 120 pictures a second, 16.7 ms for 60.
  Future<void> smooth(String name, Future<void> Function() work) async {
    frames.clear();
    await work(); // the first time also loads things, and is told alone
    await Future<void>.delayed(
      const Duration(milliseconds: 1200),
    ); // the engine sends the numbers once a second
    double slower(FrameTiming f) => max(ms(f.buildDuration), ms(f.rasterDuration));
    say(
      'frames $name, first time | ${frames.length} | worst ${frames.map(slower).fold(0.0, max).toStringAsFixed(1)}',
    );
    final fast = <double>[], normal = <double>[], worst = <double>[];
    for (var i = 0; i < _rounds; i++) {
      frames.clear();
      await work();
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      final all = [...frames];
      if (all.isEmpty) continue;
      fast.add(100 * all.where((f) => slower(f) <= 8.34).length / all.length);
      normal.add(100 * all.where((f) => slower(f) <= 16.7).length / all.length);
      worst.add(all.map(slower).reduce(max));
      if (i == 0) {
        final build = [for (final f in all) ms(f.buildDuration)]..sort();
        final raster = [for (final f in all) ms(f.rasterDuration)]..sort();
        say(
          'frames $name, one round | ${all.length} | build middle ${build[build.length ~/ 2]} 95% '
          '${build[build.length * 95 ~/ 100]} | raster middle ${raster[raster.length ~/ 2]} 95% '
          '${raster[raster.length * 95 ~/ 100]}',
        );
      }
    }
    report('frames $name, percent within 8.3 ms', fast);
    report('frames $name, percent within 16.7 ms', normal);
    report('frames $name, worst ms', worst);
  }

  testWidgets(
    'screens',
    (tester) async {
      final world = FakeWorld();
      final pdf = File('$_files/hr-policy.pdf').readAsBytesSync();
      final read = textOf(pdf);
      final sentence = read.blocks.map((b) => b.text).firstWhere((t) => t.length > 60);
      await world.addDocument('d1', 'hr-policy.pdf', sentences: [sentence], pages: read.pages, page: 1);
      for (var i = 2; i < 30; i++) {
        await world.addDocument('d$i', 'Document number $i.pdf', pages: i);
      }
      await world.originals.keep('d1', pdf);
      for (var i = 2; i < 30; i++) {
        await world.addChat('c$i', 'Chat number $i');
      }
      await world.addChat('c1', 'Annual leave');
      for (var i = 0; i < 40; i++) {
        await world.addMessage('c1', 'q$i', 'Question number $i about the leave?', mine: true);
        await world.addMessage(
          'c1',
          'a$i',
          'You get **21 days** a year [1].\n\n- Ask two weeks before.\n- ${'Five unused days move to the next year. ' * 4}',
          status: 'complete',
          citations: [
            {
              'number': 1,
              'chunkId': 'd1/0',
              'documentId': 'd1',
              'documentName': 'hr-policy.pdf',
              'quote': sentence,
              'page': 1,
            },
          ],
        );
      }
      final ChatController chat = world.controller();
      final language = Language(File('${(await getTemporaryDirectory()).path}/speed_language'));
      await tester.pumpWidget(
        LanguageScope(
          language: language,
          child: ValueListenableBuilder(
            valueListenable: language,
            builder: (_, locale, _) => MaterialApp(
              locale: locale ?? const Locale('en'),
              supportedLocales: L10n.supportedLocales,
              localizationsDelegates: L10n.localizationsDelegates,
              theme: buildTheme(Brightness.dark),
              builder: (_, child) => LanguageSweep(child: child!),
              home: ChatScreen(
                chat: chat,
                documents: world.documents,
                voice: FakeVoice(),
                openLink: (_) async => true,
                onSignOut: () {},
                onDeleteAccount: () {},
              ),
            ),
          ),
        ),
      );
      Future<void> wait(int milliseconds) => Future<void>.delayed(Duration(milliseconds: milliseconds));
      Future<void> until(Finder what) async {
        for (var i = 0; i < 100 && what.evaluate().isEmpty; i++) {
          await wait(50);
        }
        expect(what, findsWidgets);
      }

      final words = english;
      NavigatorState navigator() => tester.state<NavigatorState>(find.byType(Navigator).first);
      await until(find.byTooltip('Open navigation menu'));
      await wait(1500);
      await tester.tap(find.byTooltip('Open navigation menu'));
      await until(find.descendant(of: find.byType(ChatDrawer), matching: find.text('Annual leave')));
      await wait(600);
      await tester.tap(find.descendant(of: find.byType(ChatDrawer), matching: find.text('Annual leave')));
      await until(find.byType(MessageBubble));
      await wait(1500);

      final messages = find
          .ancestor(of: find.byType(MessageBubble).first, matching: find.byType(Scrollable))
          .first;
      await smooth('scroll the chat', () async {
        final position = tester.state<ScrollableState>(messages).position;
        final to = position.pixels < 2000 ? 6000.0 : 0.0;
        await position.animateTo(to, duration: const Duration(milliseconds: 2500), curve: Curves.easeInOut);
      });
      tester.state<ScrollableState>(messages).position.jumpTo(0);
      await wait(500);

      await smooth('open and close the menu', () async {
        await tester.tap(find.byTooltip('Open navigation menu'));
        await wait(700);
        tester.state<ScaffoldState>(find.byType(Scaffold).first).closeDrawer();
        await wait(600);
      });
      await smooth('open and close the list of models', () async {
        await tester.tap(find.byTooltip(words.chooseModel));
        await until(find.byType(ModelSheet));
        await wait(900);
        navigator().pop();
        await wait(600);
      });
      await smooth('open and close the documents', () async {
        unawaited(
          navigator().push(
            MaterialPageRoute<void>(builder: (_) => DocumentsScreen(controller: world.documents)),
          ),
        );
        await until(find.byType(DocumentsScreen));
        await wait(1200);
        navigator().pop();
        await wait(700);
      });
      await smooth('open and close a source with its page', () async {
        await tester.tap(find.text('hr-policy.pdf').last);
        await until(find.byType(LineView));
        await wait(1500);
        navigator().pop();
        await wait(600);
      });
      await tester.tap(find.text('hr-policy.pdf').last);
      await until(find.byType(LineView));
      await wait(1500);
      await smooth('open and close the whole page', () async {
        await tester.ensureVisible(find.text(words.openWholePage));
        await wait(300);
        await tester.tap(find.text(words.openWholePage));
        await until(find.byType(PagesScreen));
        await wait(1300);
        await navigator().maybePop();
        await wait(1000);
      });
      navigator().popUntil((route) => route.isFirst);
      await wait(600);
      final page = tester.state<ScaffoldState>(find.byType(Scaffold).first)..openDrawer();
      await wait(900);
      await smooth('change the language', () async {
        final english = Localizations.localeOf(tester.element(find.byType(ChatDrawer))).languageCode == 'en';
        await tester.tap(find.text(english ? 'العربية' : 'English'));
        await wait(1200);
      });
      page.closeDrawer();
      await wait(600);
      await tester.pumpWidget(const SizedBox());
      say('done screens');
    },
    timeout: const Timeout(Duration(minutes: 10)),
    skip: _only != '' && _only != 'screens',
  );

  testWidgets(
    'read one page of paper',
    (tester) async {
      final pdf = File('$_files/scanned.pdf').readAsBytesSync();
      final times = <double>[];
      for (var i = 0; i < _rounds; i++) {
        final watch = Stopwatch()..start();
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.dark),
            home: ScanScreen(
              key: ValueKey(i),
              pdf: pdf,
              pages: const [1],
              reader: const PhonePaperReader(),
              onAdd: (name, read) async => 'x',
            ),
          ),
        );
        final done = find.textContaining(RegExp('${english.checkText}|${english.allChecked}'));
        while (done.evaluate().isEmpty && watch.elapsed.inSeconds < 60) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        times.add(watch.elapsedMilliseconds / 1000);
      }
      report('paper, seconds for one page', times);
      await tester.pumpWidget(const SizedBox());
    },
    timeout: const Timeout(Duration(minutes: 8)),
    skip: _only != '' && _only != 'paper',
  );

  testWidgets(
    'the AI of the phone',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: Center(child: Text('The AI is measured'))),
        ),
      );
      final folder = getApplicationSupportDirectory().then((d) => '${d.path}/ai');
      Future<LlamaPhoneAi> start() async {
        final ai = LlamaPhoneAi(folder);
        while (!ai.known) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        return ai;
      }

      var ai = await start();
      if (!ai.has(PhoneModel.answers) || !ai.has(PhoneModel.search)) {
        return say('the AI is not on this phone');
      }
      say('memory before the AI');
      await Future<void>.delayed(const Duration(seconds: 4));

      final file = await readFile(File('$_files/hr-policy.pdf').readAsBytesSync());
      var watch = Stopwatch()..start();
      final vectors = [for (final p in file.passages) await ai.embedPassage(p.heading, p.content)];
      say(
        'document | ${file.pages} pages, ${file.passages.length} passages | seconds ${watch.elapsedMilliseconds / 1000}',
      );

      const question = 'When is the salary paid?';
      final find = <double>[], load = <double>[], first = <double>[], whole = <double>[], speed = <double>[];
      String answer = '';
      for (var i = 0; i < _rounds; i++) {
        await ai.release();
        watch = Stopwatch()..start();
        await ai.write('Say yes.', const [(mine: true, text: 'Yes?')], maxTokens: 1).drain<void>();
        load.add(watch.elapsedMilliseconds / 1000);
        await ai.embedQuestion('warm up');
        watch = Stopwatch()..start();
        final wanted = await ai.embedQuestion(question);
        final scores = [
          for (final (n, v) in vectors.indexed)
            (n, [for (var k = 0; k < v.length; k++) v[k] * wanted[k]].reduce((a, b) => a + b)),
        ]..sort((a, b) => b.$2.compareTo(a.$2));
        find.add(watch.elapsedMicroseconds / 1000);
        final hits = [
          for (final (n, s) in scores.take(6))
            Hit(
              id: 'd/$n',
              documentId: 'd',
              documentName: 'hr-policy.pdf',
              passage: file.passages[n],
              similarity: s,
            ),
        ];
        final prompt = promptFor(question, question, hits);
        watch = Stopwatch()..start();
        double? began;
        answer = '';
        await for (final part in ai.write(prompt.rules, [(mine: true, text: prompt.message)])) {
          began ??= watch.elapsedMilliseconds / 1000;
          answer += part;
        }
        first.add(began!);
        whole.add(watch.elapsedMilliseconds / 1000);
        speed.add(answer.length / (whole.last - began));
      }
      say('memory with the AI');
      await Future<void>.delayed(const Duration(seconds: 4));
      report('AI, seconds to start', load);
      report('AI, milliseconds to find the passages', find);
      report('AI, seconds to the first word', first);
      report('AI, seconds to the whole answer', whole);
      report('AI, letters in a second', speed);
      say('the answer | $answer');
      await ai.release();
      await Future<void>.delayed(const Duration(seconds: 3));
      say('memory 3 seconds after the AI');
      await Future<void>.delayed(const Duration(seconds: 12));
      say('memory 15 seconds after the AI');
      await Future<void>.delayed(const Duration(seconds: 4));
      ai.dispose();
    },
    timeout: const Timeout(Duration(minutes: 15)),
    skip: _only != '' && _only != 'ai',
  );

  tearDownAll(() => say('end'));
}
