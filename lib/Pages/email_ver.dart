import 'dart:async';
import 'package:aia_app_ui/Pages/chat_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

class EmailVer extends StatefulWidget {
  const EmailVer({Key? key}) : super(key: key);

  @override
  State<EmailVer> createState() => _EmailVerState();
}

class _EmailVerState extends State<EmailVer> {
  final _auth = FirebaseAuth.instance;
  final String firstChatId = Uuid().v1();

  bool isEmailVerified = false;
  Timer? _verificationTimer;

  @override
  void initState() {
    super.initState();
    isEmailVerified = _auth.currentUser?.emailVerified ?? false;
    if (!isEmailVerified) {
      _sendVerification();
      _startVerificationCheck();
    }
  }

  void _startVerificationCheck() {
    _verificationTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
      await _auth.currentUser?.reload();
      final verified = _auth.currentUser?.emailVerified ?? false;
      if (verified && mounted) {
        setState(() => isEmailVerified = true);
        _verificationTimer?.cancel();
        await _initializeFirstChat();
      }
    });
  }

  Future<void> _initializeFirstChat() async {
    final timeNow = DateTime.now();
    final chat = {
      'chatId': firstChatId,
      'chatTitle': 'First chat',
      'lastmessageTime': timeNow,
    };
    await FirebaseFirestore.instance
        .collection('users')
        .doc(_auth.currentUser!.uid)
        .collection('chats')
        .doc(firstChatId)
        .set(chat);
    final messageId = Uuid().v4();
    final message = {
      'messageId': messageId,
      'message': 'Welcome to the new Chat, how can I help you',
      'sentTime': timeNow,
      'isSentByMe': false,
    };
    await FirebaseFirestore.instance
        .collection('users')
        .doc(_auth.currentUser!.uid)
        .collection('chats')
        .doc(firstChatId)
        .collection('messages')
        .doc(messageId)
        .set(message);
  }

  Future<void> _sendVerification() async {
    try {
      final user = _auth.currentUser!;
      await user.sendEmailVerification();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
      }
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
      return const ChatScreen();
    }
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Theme.of(context).primaryColor,
        title: const Text(
          'Verify Your Email',
          style: TextStyle(color: Colors.white),
        ),
        centerTitle: true,
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text(
              'A verification email has been sent to your email',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            ResendEmailButton(onSend: _sendVerification),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => _auth.signOut(),
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              child: const Text('Cancel', style: TextStyle(fontSize: 24)),
            ),
          ],
        ),
      ),
    );
  }
}

class ResendEmailButton extends StatefulWidget {
  final Future<void> Function() onSend;
  const ResendEmailButton({Key? key, required this.onSend}) : super(key: key);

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
    return ElevatedButton.icon(
      onPressed:
          _counter == 0
              ? () async {
                await widget.onSend();
                _startCountdown();
              }
              : null,
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.all(
          Theme.of(context).primaryColor,
        ),
      ),
      icon: const Icon(Icons.email, size: 32, color: Colors.white),
      label: Text(
        _counter == 0 ? 'Resend Email' : 'Wait $_counter s',
        style: const TextStyle(fontSize: 24, color: Colors.white),
      ),
    );
  }
}
