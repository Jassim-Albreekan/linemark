# How the RAG is measured

- `documents` has 13 files of a made-up company, in Arabic and English: PDF, Word, text and Markdown.
- `questions.jsonl` has 60 questions: Arabic, English, questions in one language about a document in the other, and questions
  that the documents do not answer. 40 were used for tuning. 20 were kept aside for the end.
- `results` has the answers and numbers of the first version, which ran on a server with larger models.
- `paper_reading.py` measures the reading of paper.

Claude Code wrote the documents and the questions. No person has reviewed them yet. A collection this small is easier to
search than a real one, so use these numbers to compare settings, and measure again with your own documents.

## Measure the AI on the phone

This runs the search, the prompt, the model and the citations of the app on an Android device or emulator, and prints
each answer. The device needs the app of this build with the AI already downloaded in it.

```bash
adb shell mkdir -p /data/local/tmp/linemark
adb push eval/questions.jsonl test/golden/passages.json /data/local/tmp/linemark/
flutter build apk --release -t integration_test/measure_answers.dart --dart-define=SPLIT=tune
adb install -r build/app/outputs/flutter-apk/app-release.apk
adb logcat -c && adb shell am start -n io.github.jassimalbreekan.linemark/.MainActivity
adb logcat -s flutter | grep MEASURE
```

`SPLIT=test` asks the 20 questions kept aside. Install the normal app again afterwards.

## Measure other languages

`languages.jsonl` has 42 questions in 14 languages about the same documents. This asks the real AI on a computer. `LINEMARK_AI` is a folder with the two
files named in `lib/Providers/phone_ai.dart`. On Windows, `LLAMADART_NATIVE_LIB_DIR` must be the full path of `build\native_assets\windows`.

```bash
LINEMARK_AI=/path/to/files SPLIT=test flutter test eval/languages_test.dart
```
