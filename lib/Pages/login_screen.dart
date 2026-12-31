import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_facebook_auth/flutter_facebook_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:regexed_validator/regexed_validator.dart';

import '../Widgets/brand.dart';
import '../Widgets/common.dart';
import '../Widgets/movement.dart';
import '../Widgets/glyphs.dart';
import '../Widgets/language_sweep.dart';
import '../Widgets/line_icon.dart';
import '../config.dart';
import '../words.dart';

/// Signs in or creates an account. AuthGate in main.dart opens the next screen by itself.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.withFacebook = AppConfig.facebookSignIn});

  final bool withFacebook;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _again = TextEditingController();
  late final _auth = FirebaseAuth.instance;
  late final _google = GoogleSignIn();

  bool _isNew = false, _busy = false, _showPassword = false;
  int _refusals = 0; // each one shakes the button

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _again.dispose();
    super.dispose();
  }

  /// Runs one way of signing in, and shows what went wrong. Returns whether it worked.
  Future<bool> _run(Future<void> Function() signIn) async {
    if (_busy) return true;
    setState(() => _busy = true);
    final words = context.words;
    String? problem;
    try {
      await signIn();
    } on FirebaseAuthException catch (e) {
      problem = switch (e.code) {
        'invalid-credential' || 'wrong-password' => words.wrongPassword,
        'user-not-found' => words.noUser,
        'email-already-in-use' => words.emailTaken,
        'invalid-email' => words.badEmail,
        'weak-password' => words.weakPassword,
        'too-many-requests' => words.tooManyRequests,
        'network-request-failed' => words.checkInternet,
        'account-exists-with-different-credential' => words.otherSignIn,
        _ => words.wentWrong,
      };
    } on _Refused catch (e) {
      problem = e.message ?? words.wentWrong;
    } on PlatformException catch (e) {
      problem = e.message ?? words.wentWrong;
    } on Exception {
      problem = words.wentWrong;
    }
    if (!mounted) return true;
    setState(() => _busy = false);
    if (problem != null) tell(ScaffoldMessenger.of(context), problem);
    return problem == null;
  }

  Future<void> _withPassword() async {
    FocusScope.of(context).unfocus();
    if (!_form.currentState!.validate()) return setState(() => _refusals++);
    final (email, password) = (_email.text.trim(), _password.text);
    final worked = await _run(
      () => _isNew
          ? _auth.createUserWithEmailAndPassword(email: email, password: password)
          : _auth.signInWithEmailAndPassword(email: email, password: password),
    );
    if (!worked && mounted) setState(() => _refusals++);
  }

  Future<void> _withGoogle() async {
    final account = await _google.signIn();
    if (account == null) return; // the user went back
    final keys = await account.authentication;
    await _auth.signInWithCredential(
      GoogleAuthProvider.credential(idToken: keys.idToken, accessToken: keys.accessToken),
    );
  }

  Future<void> _withFacebook() async {
    final result = await FacebookAuth.instance.login(permissions: ['email', 'public_profile']);
    final token = result.accessToken;
    if (result.status == LoginStatus.success && token != null) {
      await _auth.signInWithCredential(FacebookAuthProvider.credential(token.tokenString));
    } else if (result.status != LoginStatus.cancelled) {
      throw _Refused(result.message);
    }
  }

  void _switch() {
    final (email, password) = (_email.text, _password.text);
    _form.currentState!.reset(); // takes away the errors of the other form, but also the text
    _email.text = email;
    _password.text = password;
    setState(() => _isNew = !_isNew);
  }

  @override
  Widget build(BuildContext context) => BrandPage(
    title: _isNew ? context.words.createYourAccount : context.words.promise,
    children: [
      Form(
        key: _form,
        child: AutofillGroup(
          child: Column(
            children: [
              TextFormField(
                key: const ValueKey('email'),
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                autocorrect: false,
                decoration: InputDecoration(labelText: context.words.email),
                validator: (text) => validator.email(text!.trim()) ? null : context.words.writeEmail,
              ),
              const SizedBox(height: 16),
              _passwordField(
                const ValueKey('password'),
                _password,
                label: context.words.password,
                last: !_isNew,
                check: (text) => text.isEmpty
                    ? context.words.enterPassword
                    : text.length < 6
                    ? context.words.shortPassword
                    : null,
              ),
              Resize(
                child: _isNew
                    ? Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: _passwordField(
                          const ValueKey('password2'),
                          _again,
                          label: context.words.passwordAgain,
                          last: true,
                          check: (text) => text.isEmpty
                              ? context.words.confirmPassword
                              : text != _password.text
                              ? context.words.passwordsDiffer
                              : null,
                        ),
                      )
                    : const SizedBox(width: double.infinity),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 24),
      Shake(
        times: _refusals,
        child: FilledButton(
          onPressed: _busy ? null : _withPassword,
          child: Swap(
            child: _busy
                ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(_isNew ? context.words.createAccount : context.words.logIn, key: ValueKey(_isNew)),
          ),
        ),
      ),
      Resize(
        child: _isNew
            ? const SizedBox(width: double.infinity)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 12),
                  _otherWay('Google', _withGoogle),
                  if (widget.withFacebook) ...[
                    const SizedBox(height: 12),
                    _otherWay('Facebook', _withFacebook),
                  ],
                ],
              ),
      ),
      const SizedBox(height: 16),
      TextButton(
        onPressed: _busy ? null : _switch,
        child: Text(_isNew ? context.words.haveAccount : context.words.amNew, textAlign: TextAlign.center),
      ),
      const SizedBox(height: 8),
      const LanguageSwitch(),
    ],
  );

  Widget _passwordField(
    Key key,
    TextEditingController text, {
    required String label,
    required bool last,
    required String? Function(String) check,
  }) => TextFormField(
    key: key,
    controller: text,
    obscureText: !_showPassword,
    autocorrect: false,
    enableSuggestions: false,
    textInputAction: last ? TextInputAction.done : TextInputAction.next,
    autofillHints: [_isNew ? AutofillHints.newPassword : AutofillHints.password],
    onFieldSubmitted: last ? (_) => _withPassword() : null,
    decoration: InputDecoration(
      labelText: label,
      suffixIcon: Pressing(
        child: IconButton(
          tooltip: _showPassword ? context.words.hidePassword : context.words.showPassword,
          onPressed: () => setState(() => _showPassword = !_showPassword),
          icon: LineIcon(Glyph.eye, active: _showPassword),
        ),
      ),
    ),
    validator: (value) => check(value!),
  );

  Widget _otherWay(String name, Future<void> Function() signIn) => OutlinedButton.icon(
    onPressed: _busy ? null : () => _run(signIn),
    icon: Image.asset('assets/icons/${name.toLowerCase()}.png', width: 22, excludeFromSemantics: true),
    label: Text(context.words.continueWith(name)),
  );
}

/// The other service said no, with a reason for the user.
class _Refused implements Exception {
  const _Refused(this.message);
  final String? message;
}
