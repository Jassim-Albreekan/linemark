import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../Providers/chat_controller.dart';
import '../Providers/chats_model.dart';
import '../Providers/documents.dart';
import '../Providers/message_model.dart';
import '../Providers/paper_reader.dart';
import '../Providers/source_page.dart';
import '../Providers/app_life.dart';
import '../Providers/voice.dart';
import '../Widgets/brand.dart';
import '../Widgets/chat_drawer.dart';
import '../Widgets/citation_sheet.dart';
import '../Widgets/common.dart';
import '../Widgets/composer.dart';
import '../Widgets/document_picker_sheet.dart';
import '../Widgets/download_card.dart';
import '../Widgets/empty_chat.dart';
import '../Widgets/message_bubble.dart';
import '../Widgets/movement.dart';
import '../Widgets/start_mark.dart';
import '../theme.dart';
import 'documents_screen.dart';
import 'share_screen.dart';
import '../Widgets/glyphs.dart';
import '../Widgets/line_icon.dart';
import '../config.dart';
import '../words.dart';

/// The chat: messages, the question box, and the side panel with all chats.
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.chat,
    required this.documents,
    required this.voice,
    required this.openLink,
    required this.onSignOut,
    required this.onDeleteAccount,
    this.scan,
  });

  final ChatController chat;
  final DocumentsController documents;
  final Voice voice;
  final Future<bool> Function(Uri) openLink;
  final VoidCallback onSignOut, onDeleteAccount;

  /// Takes photos of paper. Null where the phone has no scanner.
  final ScanPaper? scan;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  /// The question that was spoken. Only its answer is read aloud.
  String? _spokenQuestion;
  String? _openChat;

  /// The stop button is in the chat, so the voice stops with it.
  void _chatChanged() {
    if (widget.chat.chatId == _openChat) return;
    _openChat = widget.chat.chatId;
    widget.voice.stopSpeaking();
  }

  final _page = GlobalKey<ScaffoldState>();
  final _sendButton = GlobalKey();
  bool _panelOpen = false;

  @override
  void initState() {
    super.initState();
    _openChat = widget.chat.chatId;
    widget.chat.addListener(_chatChanged);
    widget.chat.onAnswer = (questionId, answerId, answer) {
      final visible = widget.chat.messages?.any((m) => m.messageId == answerId) ?? false;
      if (questionId == _spokenQuestion && visible && !appIsAway) widget.voice.speak(answerId, answer);
    };
  }

  @override
  void dispose() {
    widget.chat.onAnswer = null;
    widget.chat.removeListener(_chatChanged);
    super.dispose();
  }

  /// Only in the frame that shows the new question and its answer for the first time.
  bool _justSent = false;

  void _sent(String questionId, bool spoken) {
    _spokenQuestion = spoken ? questionId : null;
    _justSent = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _justSent = false);
  }

  void _openDocuments() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => DocumentsScreen(controller: widget.documents, scan: widget.scan),
    ),
  );

  void _share(Message answer, Message? question, Rect from) => Navigator.of(context).push(
    ShareScreen.route(
      ShareScreen(
        question: question?.message ?? '',
        answer: answer,
        loadPage: (c) => sourcePage(widget.documents, c),
        from: from,
      ),
      motion(context, 450),
    ),
  );

  Future<void> _openCitation(Citation c, Offset? from) async {
    final url = c.url;
    if (url == null) {
      return openSheet<void>(
        context,
        CitationSheet(
          citation: c,
          loadPassage: widget.documents.passage,
          loadPage: () => sourcePage(widget.documents, c),
          choose: () async {
            final file = await pickDocument();
            if (file != null) await widget.documents.attach(c.documentId, file.bytes);
          },
          from: from,
        ),
      );
    }
    final (messenger, words) = (ScaffoldMessenger.of(context), context.words);
    var opened = false;
    try {
      opened = await widget.openLink(url);
    } on PlatformException {
      // No browser on this phone. The message below says so.
    }
    if (!opened) tell(messenger, words.pageNotOpened);
  }

  Future<void> _pickDocuments() async {
    widget.documents.refresh();
    final ids = await openSheet<List<String>>(
      context,
      DocumentPickerSheet(documents: widget.documents, selected: widget.chat.documentIds, scan: widget.scan),
    );
    if (ids != null) widget.chat.setDocuments(ids);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= wideFrom && size.height >= 480;
    // A phone on its side has no room for the title and the keyboard.
    final typingOnSide = size.height < 480 && MediaQuery.viewInsetsOf(context).bottom > 0;
    ChatDrawer panel({required bool fixed}) => ChatDrawer(
      controller: widget.chat,
      onDocuments: _openDocuments,
      onSignOut: widget.onSignOut,
      onDeleteAccount: widget.onDeleteAccount,
      onPrivacy: () => widget.openLink(AppConfig.privacyPage),
      fixed: fixed,
    );
    return Row(
      children: [
        if (wide) panel(fixed: true),
        Expanded(
          child: ListenableBuilder(
            listenable: widget.chat,
            builder: (_, page) => Paper(
              showArt: widget.chat.messagesFailed ? false : widget.chat.messages?.isEmpty,
              child: page!,
            ),
            // Android asks the app about the Back button only if it knows that something is open.
            child: PopScope(
              canPop: wide || !_panelOpen,
              onPopInvokedWithResult: (left, _) => left ? null : _page.currentState?.closeDrawer(),
              child: Scaffold(
                key: _page,
                backgroundColor: Colors.transparent,
                appBar: typingOnSide
                    ? null
                    : AppBar(
                        leading: wide
                            ? null
                            : Pressing(
                                child: IconButton(
                                  tooltip: MaterialLocalizations.of(context).openAppDrawerTooltip,
                                  onPressed: () => _page.currentState?.openDrawer(),
                                  icon: LineIcon(Glyph.menu, active: _panelOpen),
                                ),
                              ),
                        title: ListenableBuilder(
                          listenable: widget.chat,
                          builder: (_, _) => Text(chatName(widget.chat.chat, context.words)),
                        ),
                        actions: [
                          if (!wide)
                            Pressing(
                              child: IconButton(
                                tooltip: context.words.newChat,
                                onPressed: widget.chat.newChat,
                                icon: const LineIcon(Glyph.newChat),
                              ),
                            ),
                          const SizedBox(width: 4),
                        ],
                      ),
                onDrawerChanged: (open) {
                  // Otherwise the keyboard comes back when the panel closes, and hides half of the chat.
                  if (open) FocusManager.instance.primaryFocus?.unfocus();
                  setState(() => _panelOpen = open);
                },
                drawer: wide ? null : panel(fixed: false),
                body: SafeArea(
                  left: !wide || context.rightToLeft,
                  right: !wide || !context.rightToLeft,
                  child: LayoutBuilder(builder: (context, box) => _body(context, box.maxHeight)),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _body(BuildContext context, double height) => Column(
    children: [
      Expanded(
        child: ListenableBuilder(
          listenable: Listenable.merge([widget.chat, widget.voice]),
          // One chat fades into the next. Without this, a loading circle flashes in between.
          builder: (context, _) => Swap(fit: StackFit.expand, child: _messages(context)),
        ),
      ),
      // It scrolls if there is no room, such as on a phone on its side with the keyboard open.
      ConstrainedBox(
        constraints: BoxConstraints(maxHeight: height),
        child: SingleChildScrollView(
          reverse: true,
          child: Column(
            children: [
              ListenableBuilder(
                listenable: widget.chat,
                builder: (_, _) => DownloadCard(
                  ai: widget.chat.assistant.phone,
                  models: () => widget.chat.missing,
                  reason: widget.chat.model.onPhone
                      ? context.words.aiFreeReason
                      : context.words.aiSearchReason,
                ),
              ),
              ReadingWidth(
                child: Composer(
                  sendButton: _sendButton,
                  controller: widget.chat,
                  voice: widget.voice,
                  onSent: _sent,
                  onDocuments: _pickDocuments,
                ),
              ),
            ],
          ),
        ),
      ),
    ],
  );

  Widget _messages(BuildContext context) {
    final chat = widget.chat;
    if (chat.messagesFailed) {
      return Failure(
        key: const ValueKey('failed'),
        text: context.words.chatNotLoaded,
        onRetry: chat.retryMessages,
      );
    }
    final messages = chat.messages;
    if (messages == null) {
      return Center(
        key: const ValueKey('loading'),
        child: StartMark.landedOf(context) ? const CircularProgressIndicator() : null, // the logo is there
      );
    }
    if (messages.isEmpty) {
      return EmptyChat(
        chat: chat,
        documents: widget.documents,
        onAdd: _openDocuments,
        onChoose: _pickDocuments,
      );
    }
    final newestFirst = messages.reversed.toList();
    final unanswered = chat.lastQuestionUnanswered;
    // A reversed list stays at the newest message while an answer grows.
    return ListView.builder(
      key: ValueKey(chat.chatId),
      reverse: true,
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: newestFirst.length,
      itemBuilder: (context, i) {
        final m = newestFirst[i];
        final noAnswer = unanswered && i == 0;
        final speaking = widget.voice.speakingId == m.messageId;
        return ReadingWidth(
          key: ValueKey(m.messageId),
          child: MessageBubble(
            message: m,
            isNew: i < 2 && _justSent,
            sendButton: _sendButton,
            errorText: noAnswer
                ? context.words.noAnswerYet
                : switch (chat.errorText(m)) {
                    final error? => context.words.say(error),
                    null => null,
                  },
            onRetry: i == 0 ? () => chat.retry(m) : null,
            speaking: speaking,
            onSpeak: () =>
                speaking ? widget.voice.stopSpeaking() : widget.voice.speak(m.messageId, m.message),
            onCitation: _openCitation,
            onShare: (from) =>
                _share(m, newestFirst.skip(i + 1).where((m) => m.isSentByMe).firstOrNull, from),
            onUpload: chat.documentIds.isEmpty ? _openDocuments : _pickDocuments,
            uploadLabel: chat.documentIds.isEmpty ? context.words.addDocument : context.words.chooseDocuments,
          ),
        );
      },
    );
  }
}
