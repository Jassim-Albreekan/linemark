# Performance

Measured on 31 December 2026 with a OnePlus 12R (Snapdragon 8 Gen 2, 16 GB, Android 16), in a profile build. That is the
fast build of a release, with a door for measuring. Each value is the middle one of the runs, with the lowest and the
highest in brackets.

## The AI on the phone

Both models run on the processor of the phone, without internet. The question was "When is the salary paid?" about a PDF
of 3 pages (5 passages), asked in three rounds of five. The last answer of each round was read, and it was right.

| Step | Middle | Lowest to highest | Runs |
| --- | --- | --- | --- |
| Start the answer model | 2.8 s | 2.2 to 3.2 s | 10 |
| Find the passages in the document | 23 ms | 18 to 61 ms | 15 |
| Until the first word | 5.2 s | 5.1 to 6.3 s | 15 |
| Whole answer (about 140 letters) | 7.7 s | 7.3 to 8.9 s | 15 |
| Read a PDF of 3 pages, ready for questions | 2.6 s | 2.0 to 2.9 s | 4 |

The wait for the first word is the slow part. In that time the processor reads the rules and the passages before it can
write. In the first run of the day the first word took 22.8 seconds. That happened once, with another question, and is not
in the table. The probable reason is that the phone had to load the model from its storage first.

## A very large document

A made-up text file of 871 KB (2,903 passages) was ready after about 5 minutes, and saved on the live Firebase. The battery
went from 28.1 to 30.4 degrees. After a restart of the app, the phone's AI answered a question about one sentence in that
file, with the right source. This was one file and one question.

## Memory

| Moment | Memory of the app |
| --- | --- |
| Open, before the AI | 325 to 379 MB |
| With both models | 4.3 to 4.8 GB |
| After the AI is released | 244 to 256 MB |

In one of four runs the app still had 2.3 GB three seconds after the release. In a later run it was checked again after 15
seconds, and the memory was free. Phones that show less than 5 GB of memory cannot use the answer model, and the app says so.

## Reading paper

One page with the camera reader: 1.9 s (1.5 to 2.2 s, 20 runs), from the opened page to the text on the screen.

## Heat and battery

The battery went from 25.1 to 28.2 degrees during four rounds of about two minutes, spread over 40 minutes. The phone was on
a USB cable, so the use of the battery was not measured.

## Screens

The phone draws up to 120 pictures a second, so each picture has 8.3 ms. With 16.7 ms it is still 60 a second. The table has
the middle of five rounds, after one round to warm up. The chat had 80 messages, and there were 29 documents and 29 chats.

| Movement | In time for 120 | In time for 60 | Slowest picture |
| --- | --- | --- | --- |
| Scroll a chat | 99.6 % | 100 % | 8.6 ms |
| Open and close the documents | 96.3 % | 99.0 % | 24.8 ms |
| Open and close the list of models | 95.2 % | 100 % | 12.7 ms |
| Open and close a source with its page | 90.9 % | 100 % | 10.4 ms |
| Open and close the menu | 90.7 % | 99.3 % | 21.8 ms |
| Change the language | 76.7 % | 99.3 % | 18.5 ms |
| Open and close the whole page | 74.5 % | 100 % | 16.1 ms |

The goal was 95 % of the scroll pictures in time, and scrolling is above it. The limit in the last two rows is the graphics
chip: it draws a full page of paper, or two languages at once. The slowest single picture in all rounds took 28.5 ms.

## Start and size

A cold start takes 0.96 s until the first picture (0.92 to 1.05 s, 10 runs, with a signed-in user).

The release APK for 64-bit phones has 91 MB. The AI models are a separate download of 3 GB.

## Screen sizes

A test walks through the app on 9 sizes, from 320x480 to 1280x800, in English and Arabic, with normal and double text. That
is 36 runs. On four screens with a text field it also opens the keyboard. Nothing may run over the edge, and each button on
the way must be reachable. The test does not notice text that is shortened with three dots.

A second test uses the real app on an Android emulator in 6 sizes: phone, small phone, phone held sideways, foldable, and
tablet upright and sideways. It signs up, opens the email link, asks a question, renames the chat, changes the language,
deletes the chat, signs out, logs in again and deletes the account. Firebase runs on the computer with the real rules, together with our real function. Only the
online AI is a stand-in.

These tests found three mistakes, all with little room on the screen. The window to rename a chat lost its text field, the
options of a chat were cut off with large Arabic text, and the photo of a scan was in the way of the keyboard. All three
are fixed.

## Run it yourself

The app test needs a running emulator, the Firebase CLI and the Python packages of `functions`.

```bash
firebase emulators:start --project demo-aia --only auth,firestore
```

```bash
FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099 python integration_test/local_ai.py
```

```bash
adb reverse tcp:9099 tcp:9099 && adb reverse tcp:8080 tcp:8080 && adb reverse tcp:5001 tcp:5001
flutter test integration_test/app_test.dart --dart-define=LOCAL_HOST=127.0.0.1
```

Flutter removes the app from the device after a test, so use a device without your own Linemark.

The speed test takes the place of an installed Linemark, and keeps its data. Install the normal app again afterwards. The
build needs your own `android/app/google-services.json`.

```bash
adb shell mkdir -p /data/local/tmp/linemark
adb push test/files/hr-policy.pdf test/files/scanned.pdf /data/local/tmp/linemark/
flutter build apk --profile --target-platform android-arm64 -t integration_test/speed_test.dart
adb install -r build/app/outputs/flutter-apk/app-profile.apk
adb shell am start -n io.github.jassimalbreekan.linemark/.MainActivity
adb logcat -s flutter | grep SPEED
```

The part with the screens uses a test database that refuses to run in a profile build. For that part, copy the package
`plugin_platform_interface`, set `assertionsEnabled` to `true` in it, and point to the copy in `pubspec_overrides.yaml`.
The AI part needs the models, so download them in the app first.
