# Run it yourself

You need [Flutter](https://docs.flutter.dev/get-started/install) 3.47 or newer. For the local Firebase you also need Node.js, Java 25 or newer
and the Firebase CLI (`npm install -g firebase-tools`), and [uv](https://docs.astral.sh/uv/) for the Python part.

## 1. Try it with a local Firebase

This needs no account, no key and no money. Debug builds always use the local Firebase, so test accounts cost nothing.

```bash
git clone https://github.com/Jassim-Albreekan/linemark.git
cd linemark
flutter pub get
firebase emulators:start --project demo-aia --only auth,firestore
```

In a second terminal, start an Android emulator and the app:

```bash
flutter run
```

Create an account in the app. The local Firebase sends no email. It prints the link in the first terminal: open it, and the app goes on by itself.
Gemma, the free AI on the phone, works right after its download of 3 GB. Use an emulator with at least 6 GB of memory and 8 GB of free storage.

To see the online models without keys, start the stand-in as well. It gives fixed answers.

```bash
cd functions
uv venv --python 3.13 venv
uv pip install --python venv -r requirements.txt pytest
cd ..
functions/venv/bin/python integration_test/local_ai.py      # Windows: functions\venv\Scripts\python
```

## 2. Use your own Firebase project

1. Create a project in the [Firebase console](https://console.firebase.google.com). Turn on **Authentication** (email and password, and Google if you want
   it) and **Firestore**.
2. Add an Android app. The ID is `io.github.jassimalbreekan.linemark`, or your own if you change it in `android/app/build.gradle.kts`. Google sign-in
   also needs the SHA-1 of your signing key there.
3. Save its `google-services.json` as `android/app/google-services.json`. Git ignores this file.
4. Put the access rules online. Without them nobody can read or write anything:

```bash
firebase deploy --project YOUR_PROJECT --only firestore:rules
flutter run --profile
```

Profile and release builds use this project.

## 3. Add your own API keys for OpenRouter and OpenAI

Gemma on the phone needs no key. The two online models do, and **you need your own keys**. This repository has none.

| Model | Where you get the key | Price |
| --- | --- | --- |
| OpenRouter | [openrouter.ai/keys](https://openrouter.ai/keys) | Free models, 50 questions a day for all users together. More after buying credit once |
| OpenAI | [platform.openai.com/api-keys](https://platform.openai.com/api-keys) | Paid. Add credit to the account first |

**The keys go into the secrets of your Firebase function, and nowhere else.** They never go into the app: everybody who has an APK can
read what is inside it. The Firebase project must be on the Blaze plan. Each command asks for a key:

```bash
firebase functions:secrets:set OPENROUTER_API_KEY --project YOUR_PROJECT
firebase functions:secrets:set OPENAI_API_KEY --project YOUR_PROJECT
firebase deploy --project YOUR_PROJECT --only functions
```

The function needs both secrets. For a model you do not want, type `none`: the list in the app then shows that it does not work.

If the last command says `User code failed to load ... Timeout after 10000`, set `FUNCTIONS_DISCOVERY_TIMEOUT=90` and try again.

**Spending limits for OpenAI** are in `functions/money.py`: 1 dollar a day for one user, 3 a day for all, and 8 in total. To change the total, make the
document `spending/everyone` in Firestore with a number field `credit`. With `0` nobody can use the paid model. Set a budget in Google Cloud as well.

## 4. Build your own APK

```bash
flutter build apk --release --target-platform android-arm64
```

Without your own key it is signed with the debug key, which is fine for a test. For a real release, make a key with `keytool` and write
`android/private.properties`. Git ignores this file too.

```properties
storeFile=C:/path/to/your-key.jks
storePassword=...
keyAlias=...
keyPassword=...
```

Facebook sign-in is off. To use it, add `facebookAppId` and `facebookClientToken` to the same file and build with `--dart-define=FACEBOOK_SIGN_IN=true`.

## 5. iPhone

You need a Mac with Xcode. The app needs iOS 16.4 or newer.

```bash
flutter run
```

- Debug builds use the local Firebase, as on Android.
- For your own project, add an iOS app in the Firebase console and save its file as `ios/Runner/GoogleService-Info.plist`. For Google sign-in, also add its
  `REVERSED_CLIENT_ID` as a URL type in `ios/Runner/Info.plist`.
- On a real iPhone, choose your team in Xcode under "Signing & Capabilities".

The iPhone version was built and tested on a simulator only, never on a real iPhone.

## Tests

```bash
flutter test
```

The path of the project must have no spaces for this. If it has some, `test.ps1` does it on Windows.

The function and the Firestore rules are tested against the local Firebase:

```bash
firebase emulators:exec --project demo-aia --only auth,firestore "cd functions && venv/bin/python -m pytest tests"
firebase emulators:exec --project demo-aia --only auth,firestore "cd backend && uv run pytest tests/test_firestore_rules.py"
```

GitHub runs all of them for each change, together with a test of the real app on an iPhone simulator.
