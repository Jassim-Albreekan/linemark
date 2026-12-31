import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../Providers/app_life.dart';
import '../Providers/sign_out.dart';
import '../Providers/user_model.dart';
import '../Widgets/brand.dart';
import '../Widgets/common.dart';
import 'home_page.dart';
import '../Widgets/glyphs.dart';
import '../Widgets/line_icon.dart';
import '../words.dart';

/// Every signed-in user passes through here: it creates the profile, and waits for the email check.
class EmailVer extends StatefulWidget {
  const EmailVer({super.key, required this.user});
  final User user;

  @override
  State<EmailVer> createState() => _EmailVerState();
}

class _EmailVerState extends State<EmailVer> {
  final _auth = FirebaseAuth.instance;

  bool isEmailVerified = false;
  Timer? _verificationTimer;

  @override
  void initState() {
    super.initState();
    ensureUserProfile(
      FirebaseFirestore.instance,
      uid: widget.user.uid,
      email: widget.user.email,
      displayName: widget.user.displayName,
    ).catchError((Object _) {}); // offline: it runs again at the next start
    isEmailVerified = _auth.currentUser?.emailVerified ?? false;
    if (!isEmailVerified) {
      _sendVerification();
      _startVerificationCheck();
    }
  }

  void _startVerificationCheck() {
    _verificationTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
      if (appIsAway) return;
      try {
        await _auth.currentUser?.reload();
        if (!(_auth.currentUser?.emailVerified ?? false)) return;
        // The old token still says "not verified", and the server would refuse it.
        await _auth.currentUser?.getIdToken(true);
        _verificationTimer?.cancel();
        if (mounted) setState(() => isEmailVerified = true);
      } on FirebaseAuthException {
        // No connection. The timer tries again.
      }
    });
  }

  Future<void> _sendVerification() async {
    try {
      final user = _auth.currentUser!;
      await user.sendEmailVerification();
    } on Exception {
      if (mounted) tell(ScaffoldMessenger.of(context), context.words.emailNotSent);
    }
  }

  @override
  void dispose() {
    _verificationTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (isEmailVerified) {
      return HomePage(user: widget.user);
    }
    return BrandPage(
      title: context.words.checkEmail,
      children: [
        Text(
          context.words.sentLink(widget.user.email ?? context.words.yourEmail),
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        const SizedBox(height: 24),
        ResendEmailButton(onSend: _sendVerification),
        const SizedBox(height: 8),
        TextButton(onPressed: signOut, child: Text(context.words.otherAccount)),
      ],
    );
  }
}

/// Sends the email again, at most once a minute.
class ResendEmailButton extends StatefulWidget {
  final Future<void> Function() onSend;
  const ResendEmailButton({super.key, required this.onSend});

  @override
  State<ResendEmailButton> createState() => _ResendEmailButtonState();
}

class _ResendEmailButtonState extends State<ResendEmailButton> {
  int _counter = 60;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _startCountdown();
  }

  void _startCountdown() {
    setState(() => _counter = 60);
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      setState(() {
        if (_counter > 0) {
          _counter--;
        } else {
          _timer?.cancel();
        }
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Pressing(
      enabled: _counter == 0,
      child: FilledButton.icon(
        onPressed: _counter == 0
            ? () async {
                await widget.onSend();
                if (mounted) _startCountdown();
              }
            : null,
        icon: LineIcon(Glyph.mail, active: _counter > 0),
        label: Text(_counter == 0 ? context.words.sendEmailAgain : context.words.sendAgainIn(_counter)),
      ),
    );
  }
}
