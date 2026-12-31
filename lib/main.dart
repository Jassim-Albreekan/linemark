import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'Pages/email_ver.dart';
import 'Pages/login_screen.dart';
import 'Providers/language.dart';
import 'Widgets/language_sweep.dart';
import 'Widgets/movement.dart';
import 'Widgets/start_mark.dart';
import 'app_name.dart';
import 'config.dart';
import 'theme.dart';
import 'words.dart';

/// Starts Firebase and reads the saved language, then opens the app.
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  await AppConfig.setUpFirebase();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  runApp(MyApp(language: await Language.open()));
}

/// The app: its colours, its language, and the first screen for this user.
class MyApp extends StatelessWidget {
  const MyApp({super.key, required this.language});

  final Language language;

  @override
  Widget build(BuildContext context) => LanguageScope(
    language: language,
    child: ValueListenableBuilder(valueListenable: language, builder: (_, locale, _) => app(locale)),
  );

  MaterialApp app(Locale? locale) {
    return MaterialApp(
      title: appName,
      locale: locale,
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      restorationScopeId: 'app', // Android may close the app in the background: a typed question comes back
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ThemeMode.dark, // use ThemeMode.system to follow the phone
      // For the clock and the battery. An AppBar sets this itself.
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: Theme.of(context).appBarTheme.systemOverlayStyle!,
        child: LanguageSweep(child: child!),
      ),
      home: const AuthGate(),
    );
  }
}

/// Shows the sign-in screen or the app, and follows every sign-in and sign-out by itself.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        final waiting = snapshot.connectionState == ConnectionState.waiting;
        final user = snapshot.data;
        return StartMark(
          ready: !waiting,
          child: waiting
              ? const Scaffold()
              : user == null
              ? const LoginScreen()
              // It may fade in, but never out: at sign-out the old page must be gone at once, because leaveApp in
              // sign_out.dart then closes the database.
              : ColoredBox(
                  color: Theme.of(context).scaffoldBackgroundColor,
                  child: Appear(
                    key: ValueKey(user.uid),
                    child: EmailVer(user: user),
                  ),
                ),
        );
      },
    );
  }
}
