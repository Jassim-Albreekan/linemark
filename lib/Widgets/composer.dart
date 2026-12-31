import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../Providers/chat_controller.dart';
import '../Providers/text_direction.dart';
import '../Providers/voice.dart';
import '../theme.dart';
import 'common.dart';
import 'model_sheet.dart';
import 'movement.dart';
import 'start_mark.dart';
import 'voice_bars.dart';
import 'glyphs.dart';
import 'line_icon.dart';
import '../words.dart';

/// The question box: the text, where to look, who answers, the microphone, and send or stop.
class Composer extends StatefulWidget {
  const Composer({
    super.key,
    required this.controller,
    required this.voice,
    required this.onSent,
    required this.onDocuments,
    this.sendButton,
  });

  final ChatController controller;
  final Voice voice;

  /// Called with the question's ID, and whether it was spoken.
  final void Function(String questionId, bool spoken) onSent;

  /// Shows the documents, and ends when they are closed.
  final Future<void> Function() onDocuments;

  /// The key for the send button. A new question starts there.
  final GlobalKey? sendButton;

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> with RestorationMixin {
  final _draft = RestorableTextEditingController();
  TextEditingController get _text => _draft.value;
  int _recording = 0; // words of an older recording are ignored

  @override
  String get restorationId => 'composer';

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) =>
      registerForRestoration(_draft, 'draft');

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  void _send({bool spoken = false}) {
    final id = widget.controller.send(_text.text);
    if (id == null) return;
    HapticFeedback.lightImpact();
    _recording++;
    if (widget.voice.listening) widget.voice.stopListening();
    _text.clear();
    // On the field itself. Else it gets the focus back, and the keyboard opens, when a source is closed.
    if (!spoken) FocusManager.instance.primaryFocus?.unfocus();
    widget.voice.stopSpeaking();
    widget.onSent(id, spoken);
  }

  Future<void> _microphone() async {
    HapticFeedback.lightImpact();
    if (widget.voice.listening) return widget.voice.stopListening();
    final messenger = ScaffoldMessenger.of(context);
    final message = context.words.noMicrophone;
    final recording = ++_recording;
    final chat = widget.controller.chatId;
    final before = _text.text.trim();
    final started = await widget.voice.listen(
      language: Localizations.localeOf(context).languageCode,
      onWords: (words, isFinal) {
        if (!mounted || recording != _recording) return;
        if (widget.controller.chatId != chat) {
          _recording++; // the user opened another chat, so this is not a question for it
          widget.voice.stopListening();
          return;
        }
        _text.text = [before, words].where((t) => t.isNotEmpty).join(' ');
        if (isFinal && words.trim().isNotEmpty) _send(spoken: true);
      },
    );
    if (!started) tell(messenger, message);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // At most about a fifth of the screen.
    final lines = (MediaQuery.sizeOf(context).height * .22 / MediaQuery.textScalerOf(context).scale(25))
        .floor()
        .clamp(1, 6);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      child: ListenableBuilder(
        listenable: widget.controller,
        builder: (_, box) {
          final chat = widget.controller;
          return LineSpot(on: chat.messagesFailed ? true : chat.messages?.isNotEmpty, edge: true, child: box);
        },
        child: Material(
          color: colors.surface,
          elevation: 3,
          shadowColor: colors.shadow.withValues(alpha: .35),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
            side: BorderSide(color: colors.outlineVariant),
          ),
          child: ListenableBuilder(
            listenable: Listenable.merge([widget.controller, widget.voice, _text]),
            builder: (context, _) {
              final listening = widget.voice.listening;
              return Column(
                children: [
                  TextField(
                    controller: _text,
                    minLines: 1,
                    maxLines: lines,
                    maxLength: 2000,
                    textCapitalization: TextCapitalization.sentences,
                    textDirection: _text.text.isEmpty ? null : directionOf(_text.text),
                    style: Theme.of(context).textTheme.bodyLarge,
                    decoration: InputDecoration(
                      hintText: listening ? context.words.listening : context.words.askAnything,
                      hintStyle: TextStyle(color: colors.onSurfaceVariant),
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                      counterText: _text.text.length > 1800 ? null : '',
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
                    child: _buttons(colors, answering: widget.controller.isAnswering, listening: listening),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buttons(ColorScheme colors, {required bool answering, required bool listening}) {
    final count = widget.controller.documentIds.length;
    return Row(
      children: [
        WhileOpen(
          builder: (context, open, during) => Pressing(
            child: IconButton(
              tooltip: context.words.chatUses(count),
              onPressed: () => during(widget.onDocuments),
              icon: Badge(
                isLabelVisible: count > 0,
                backgroundColor: colors.primary,
                textColor: colors.onPrimary,
                label: ExcludeSemantics(
                  // the tooltip says it
                  child: Swap(scale: true, child: Text('$count', key: ValueKey(count))),
                ),
                child: LineIcon(Glyph.documents, active: open || count > 0),
              ),
            ),
          ),
        ),
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            // Nobody chooses a model while they speak.
            child: Swap(
              alignment: AlignmentDirectional.centerStart,
              child: listening && motion(context) != Duration.zero
                  ? Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: VoiceBars(widget.voice.level),
                    )
                  : ModelButton(controller: widget.controller),
            ),
          ),
        ),
        Pressing(
          enabled: !answering,
          child: IconButton(
            tooltip: listening ? context.words.stopListening : context.words.speak,
            onPressed: answering ? null : _microphone,
            icon: LineIcon(Glyph.microphone, active: listening),
          ),
        ),
        IconButton.filled(
          key: widget.sendButton,
          // Round to send, more like a square to stop.
          style: IconButton.styleFrom(
            backgroundColor: colors.marker,
            foregroundColor: colors.onMarker,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(answering ? 12 : 20)),
          ),
          tooltip: answering ? context.words.stopAnswer : context.words.send,
          onPressed: answering
              ? widget.controller.stop
              : _text.text.trim().isEmpty
              ? null
              : _send,
          icon: LineIcon(Glyph.send, active: answering),
        ),
      ],
    );
  }
}
