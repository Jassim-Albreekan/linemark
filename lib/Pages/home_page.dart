import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../Providers/app_life.dart';
import '../Providers/assistant.dart';
import '../Providers/chat_controller.dart';
import '../Providers/chat_repository.dart';
import '../Providers/cloud_ai.dart';
import '../Providers/documents.dart';
import '../Providers/originals.dart';
import '../Providers/paper_reader.dart';
import '../Providers/phone_ai.dart';
import '../Providers/sign_out.dart';
import '../Providers/voice.dart';
import '../Widgets/common.dart';
import '../config.dart';
import 'chat_screen.dart';
import '../words.dart';

/// Builds everything one signed-in user needs, and closes it again at sign-out.
class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.user});
  final User user;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  // The support folder: Android never empties it, unlike the cache folder.
  late final _phone = LlamaPhoneAi(
    getApplicationSupportDirectory().then((d) => '${d.path}/ai'),
    host: AppConfig.modelHost,
  );
  late final _cloud = CloudAi(
    base: AppConfig.cloudAi,
    token: ({bool refresh = false}) => widget.user.getIdToken(refresh),
  );
  late final _originals = Originals(
    getApplicationSupportDirectory().then((d) => Directory('${d.path}/originals_${widget.user.uid}')),
  );
  late final _documents = DocumentsController(
    db: FirebaseFirestore.instance,
    uid: widget.user.uid,
    ai: _phone,
    originals: _originals,
  )..onSaveFailed = _saveFailed;
  late final _chat = ChatController(
    Assistant(
      chats: ChatRepository(db: FirebaseFirestore.instance, uid: widget.user.uid)..onSaveFailed = _saveFailed,
      documents: _documents,
      phone: _phone,
      cloud: _cloud,
    ),
  );
  late final _voice = Voice();
  late final AppLife _life;
  ScanPaper? _scan;

  @override
  void initState() {
    super.initState();
    _life = AppLife(phone: _phone, voice: _voice, isBusy: () => _chat.isBusy);
    _chat.onFreeModelChosen = _saveModel;
    _restoreModel();
    _findScanner();
    _clearTemporary();
  }

  Future<void> _clearTemporary() async =>
      clearTemporary([Directory.systemTemp, await getTemporaryDirectory()]);

  Future<void> _findScanner() async {
    final scan = await findScanner();
    if (mounted) setState(() => _scan = scan);
  }

  Future<File> get _modelFile async =>
      File('${(await getApplicationSupportDirectory()).path}/model_${widget.user.uid}');

  Future<void> _saveModel(String id) async {
    try {
      (await _modelFile).writeAsStringSync(id);
    } on Exception {
      // Then the next start uses the first model again.
    }
  }

  Future<void> _restoreModel() async {
    try {
      final id = await (await _modelFile).readAsString();
      if (mounted) _chat.restoreModel(id);
    } on Exception {
      // Nothing was chosen yet.
    }
  }

  void _saveFailed() {
    if (mounted) tell(ScaffoldMessenger.of(context), context.words.notSaved);
  }

  Future<void> _signOut() async {
    final scans = await _originals.scans().catchError((Object _) => 0, test: (e) => e is FileSystemException);
    if (mounted && await mayLoseScans(context, scans, unfinished: _documents.unfinished)) await _leave();
  }

  Future<void> _deleteAccount() async {
    final words = context.words;
    if (!await askDelete(context, title: words.deleteAccountAsk, text: words.deleteAccountText)) return;
    if (!mounted) return;
    tell(ScaffoldMessenger.of(context), words.deletingAccount);
    await tryOrTell(context, () async {
      await _chat.stopAll();
      await _cloud.deleteAccount();
      await _leave(deleted: true);
    });
  }

  /// After a [deleted] account nothing is left to send.
  Future<void> _leave({bool deleted = false}) => leaveApp(
    uid: widget.user.uid,
    notes: getApplicationSupportDirectory,
    stop: _chat.stopAll,
    sent: deleted ? () async {} : FirebaseFirestore.instance.waitForPendingWrites,
    signOut: () async {
      await signOut();
      // The pages belong to this person, also when their text still waits for the internet.
      try {
        await _clearTemporary();
        await _originals.clear();
      } on FileSystemException {
        // Then the folder stays, and only this person can see it in the app.
      }
    },
    forget: () async {
      await FirebaseAuth.instance.authStateChanges().firstWhere((user) => user == null);
      await WidgetsBinding.instance.endOfFrame; // now this page and its listeners are closed
      await FirebaseFirestore.instance.terminate();
      await FirebaseFirestore.instance.clearPersistence();
    },
  );

  @override
  void dispose() {
    _life.dispose();
    _chat.dispose();
    _documents.dispose();
    _voice.dispose();
    _cloud.close();
    _phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ChatScreen(
    chat: _chat,
    documents: _documents,
    voice: _voice,
    openLink: (uri) => launchUrl(uri, mode: LaunchMode.externalApplication),
    onSignOut: _signOut,
    onDeleteAccount: _deleteAccount,
    scan: _scan,
  );
}

/// Asks before the photos of [scans] scans, or [unfinished] documents, are deleted. They are nowhere else.
Future<bool> mayLoseScans(BuildContext context, int scans, {int unfinished = 0}) async =>
    scans + unfinished == 0 ||
    await ask(
      context,
      text: [
        if (scans > 0) context.words.losingScans(scans),
        if (unfinished > 0) context.words.losingUnfinished(unfinished),
      ].join('\n\n'),
      no: context.words.cancel,
      yes: context.words.signOut,
    );
