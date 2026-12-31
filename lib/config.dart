import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Where the app connects to.
///
/// - Debug builds use the Firebase emulators on this computer. From an Android emulator, 10.0.2.2 is the computer.
///   For a phone with a USB cable: adb reverse for 9099, 8080 and 5001, and --dart-define=LOCAL_HOST=127.0.0.1
/// - Profile and release builds use the live Firebase project.
abstract final class AppConfig {
  static final _localHost = const bool.hasEnvironment('LOCAL_HOST')
      ? const String.fromEnvironment('LOCAL_HOST')
      : defaultTargetPlatform == TargetPlatform.android
      ? '10.0.2.2'
      : '127.0.0.1';

  /// Where the phone downloads its AI. A local copy saves time in tests.
  static const modelHost = String.fromEnvironment('MODEL_HOST', defaultValue: 'https://huggingface.co');

  /// Needs an own Facebook app: see the README.
  static const facebookSignIn = bool.fromEnvironment('FACEBOOK_SIGN_IN');

  static final privacyPage = Uri.parse('https://github.com/Jassim-Albreekan/linemark/blob/main/PRIVACY.md');

  /// Our Firebase function for the online models.
  static Uri get cloudAi {
    final project = Firebase.app().options.projectId;
    return Uri.parse(
      kDebugMode
          ? 'http://$_localHost:5001/$project/europe-west1/ai'
          : 'https://europe-west1-$project.cloudfunctions.net/ai',
    );
  }

  static Future<void> setUpFirebase() async {
    // The copy on the phone makes the app work without internet, so Firestore must not throw parts of it away.
    FirebaseFirestore.instance.settings = const Settings(
      persistenceEnabled: true,
      cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
    );
    if (!kDebugMode) return;
    await FirebaseAuth.instance.useAuthEmulator(_localHost, 9099, automaticHostMapping: false);
    FirebaseFirestore.instance.useFirestoreEmulator(_localHost, 8080, automaticHostMapping: false);
  }
}
