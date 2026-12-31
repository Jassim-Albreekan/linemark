import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../Providers/message_model.dart';
import '../Providers/text_direction.dart';
import '../theme.dart';
import 'brand.dart';
import 'ink_drop.dart';
import 'movement.dart';
import 'glyphs.dart';
import 'line_icon.dart';
import '../words.dart';

/// A question in a bubble, or an answer with its sources.
class MessageBubble extends StatefulWidget {
  const MessageBubble({
    super.key,
    required this.message,
    this.errorText,
    this.onRetry,
    this.onSpeak,
    this.speaking = false,
    this.onCitation,
    this.onShare,
    this.onUpload,
    this.uploadLabel,
    this.isNew = false,
    this.sendButton,
  });

  final Message message;
  final String? errorText;
  final VoidCallback? onRetry, onSpeak, onUpload;
  final bool speaking;

  /// Opens a source. Also tells where on the screen its number was tapped, if that is known.
  final void Function(Citation, Offset? from)? onCitation;

  /// Shares a finished answer. Also tells where on the screen it stands.
  final void Function(Rect from)? onShare;
  final String? uploadLabel;

  /// Whether it was just sent, or just begins to answer. Then it comes out of the question box. Only read once.
  final bool isNew;

  /// Where the drop of ink for a new question comes from.
  final GlobalKey? sendButton;

  @override
  State<MessageBubble> createState() => _MessageBubbleState();
}

class _MessageBubbleState extends State<MessageBubble> {
  /// Whether the answer was written while we watched. Only then its sources move.
  bool _watched = false;

  @override
  void initState() {
    super.initState();
    _watched = widget.message.status == 'streaming';
  }

  @override
  void didUpdateWidget(MessageBubble old) {
    super.didUpdateWidget(old);
    _watched |= widget.message.status == 'streaming';
  }

  void _share() {
    final box = context.findRenderObject()! as RenderBox;
    widget.onShare!(box.localToGlobal(Offset.zero) & box.size);
  }

  @override
  Widget build(BuildContext context) {
    final MessageBubble(:message, :errorText, :onRetry, :onUpload, :onCitation) = widget;
    final mine = message.isSentByMe;
    final colors = Theme.of(context).colorScheme;
    final streaming = message.status == 'streaming';
    final hasText = message.message.isNotEmpty;
    final text = Directionality(
      key: const ValueKey('text'),
      textDirection: directionOf(message.message),
      child: SizedBox(
        width: mine ? null : double.infinity, // Arabic answers start at the right edge
        child: _AnswerText(message: message, onCitation: onCitation),
      ),
    );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (mine)
          text
        else
          Swap(
            alignment: AlignmentDirectional.topStart,
            child: hasText
                ? text
                : streaming
                ? const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Working())
                : const SizedBox.shrink(),
          ),
        if (message.status == 'stopped')
          Text(context.words.stopped, style: Theme.of(context).textTheme.bodyMedium),
        if (errorText != null) ...[
          Text(errorText, style: TextStyle(color: colors.error)),
          if (onRetry != null)
            Pressing(
              child: TextButton.icon(
                onPressed: onRetry,
                icon: const LineIcon(Glyph.retry),
                label: Text(context.words.tryAgain),
              ),
            ),
        ],
        if (message.errorCode == 'no_documents' && onUpload != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Pressing(
              child: FilledButton.icon(
                onPressed: onUpload,
                icon: const LineIcon(Glyph.upload),
                label: Text(widget.uploadLabel ?? context.words.addDocument),
              ),
            ),
          ),
        if (message.citations.isNotEmpty) const SizedBox(height: 8),
        for (final (i, c) in message.citations.indexed)
          Appear(
            key: ValueKey(c.number),
            animate: _watched,
            order: i,
            child: _Source(
              citation: c,
              isNew: _watched,
              order: i,
              onTap: (from) => onCitation?.call(c, from),
            ),
          ),
        if (!mine && hasText && !streaming)
          Appear(
            animate: _watched,
            order: message.citations.length,
            child: _Actions(
              text: message.message,
              speaking: widget.speaking,
              onSpeak: widget.onSpeak,
              onShare: message.status == 'complete' && widget.onShare != null ? _share : null,
            ),
          ),
      ],
    );
    return Appear(
      animate: widget.isNew,
      grow: true,
      child: mine
          ? _question(colors, content)
          : Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
              // The page grows smoothly while the answer gets longer.
              child: Resize(
                child: SizedBox(width: double.infinity, child: content),
              ),
            ),
    );
  }

  Widget _question(ColorScheme colors, Widget content) => Align(
    alignment: AlignmentDirectional.centerEnd,
    child: Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(56, 12, 16, 8),
      child: InkDrop(
        animate: widget.isNew,
        from: widget.sendButton,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        decoration: BoxDecoration(
          color: colors.primaryContainer,
          borderRadius: const BorderRadius.all(Radius.circular(20)).copyWith(
            bottomRight: context.rightToLeft ? null : const Radius.circular(6),
            bottomLeft: context.rightToLeft ? const Radius.circular(6) : null,
          ),
        ),
        child: content,
      ),
    ),
  );
}

/// Copy, read aloud and share, below a finished answer.
class _Actions extends StatefulWidget {
  const _Actions({required this.text, required this.speaking, required this.onSpeak, required this.onShare});

  final String text;
  final bool speaking;
  final VoidCallback? onSpeak;

  /// Null for an answer without an end.
  final VoidCallback? onShare;

  @override
  State<_Actions> createState() => _ActionsState();
}

class _ActionsState extends State<_Actions> with Flash {
  Future<void> _copy() async {
    final (view, direction) = (View.of(context), Directionality.of(context));
    await Clipboard.setData(ClipboardData(text: widget.text));
    if (!mounted) return;
    flash();
    SemanticsService.sendAnnouncement(
      view,
      context.words.copied,
      direction,
    ); // a changed icon says nothing by itself
  }

  @override
  Widget build(BuildContext context) {
    return Transform.translate(
      offset: Offset(
        context.rightToLeft ? 12 : -12,
        0,
      ), // the icons stand under the text, not their tap areas
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Pressing(
            child: IconButton(
              tooltip: flashing ? context.words.copied : context.words.copy,
              iconSize: 22,
              icon: LineIcon(Glyph.copy, active: flashing),
              onPressed: _copy,
            ),
          ),
          Pressing(
            enabled: widget.onSpeak != null,
            child: IconButton(
              tooltip: widget.speaking ? context.words.stopReading : context.words.readAloud,
              iconSize: 22,
              icon: LineIcon(Glyph.speaker, active: widget.speaking),
              onPressed: widget.onSpeak,
            ),
          ),
          if (widget.onShare != null)
            Pressing(
              child: IconButton(
                tooltip: context.words.share,
                iconSize: 22,
                icon: const LineIcon(Glyph.share),
                onPressed: widget.onShare,
              ),
            ),
        ],
      ),
    );
  }
}

/// One source under an answer: its number as a marked tab, the name and the page.
class _Source extends StatelessWidget {
  const _Source({required this.citation, required this.isNew, required this.order, required this.onTap});
  final Citation citation;
  final bool isNew;
  final int order;

  /// Called with the middle of the number on the screen.
  final ValueChanged<Offset> onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final c = citation, host = citation.url?.host;
    final row = Pressing(
      child: InkWell(
        onTap: () {
          final box = context.findRenderObject()! as RenderBox;
          onTap(
            box.localToGlobal(Offset(context.rightToLeft ? box.size.width - 13 : 13, box.size.height / 2)),
          );
        },
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              MarkerFill(
                animate: isNew,
                order: order + 2, // the marker comes after the row
                child: Container(
                  constraints: const BoxConstraints(minWidth: 26),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  child: Text(
                    '${c.number}',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: colors.onMarker, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              if (c.url != null)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: LineIcon(Glyph.web, size: 22, color: colors.primary, label: context.words.webPage),
                ),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.documentName,
                      textDirection: directionOf(c.documentName),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    // A page can give itself any title. Its address is real, so it is never cut.
                    if (host != null && host != c.documentName)
                      Text(
                        host,
                        textDirection: TextDirection.ltr,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
              if (c.page != null) ...[
                const SizedBox(width: 8),
                Text(context.words.pageShort(c.page!), style: Theme.of(context).textTheme.bodyMedium),
              ],
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
    return Material(
      type: MaterialType.transparency,
      child: Semantics(
        container: true, // or it becomes one with the whole answer
        button: true,
        child: row,
      ),
    );
  }
}

/// The end of an answer that is still being written: the newest words are pale, like ink that is not dry yet.
///
/// It needs no animation of its own, because each new word makes the ones before it darker. The colour only changes at
/// spaces, or Arabic letters would lose the connection to their neighbours.
List<TextSpan> wetInk(String text, Color ink) {
  const strengths = [.75, .5, .3];
  final words = RegExp(r'\S+\s*').allMatches(text).toList();
  final wet = words.skip(words.length - min(words.length, strengths.length)).toList();
  return [
    TextSpan(text: text.substring(0, wet.firstOrNull?.start ?? text.length)),
    for (final (i, word) in wet.indexed)
      TextSpan(
        text: word[0],
        style: TextStyle(color: ink.withValues(alpha: strengths[strengths.length - wet.length + i])),
      ),
  ];
}

/// The text of a message. The marks of its citations, such as [1], can be tapped.
class _AnswerText extends StatefulWidget {
  const _AnswerText({required this.message, this.onCitation});

  final Message message;
  final void Function(Citation, Offset? from)? onCitation;

  @override
  State<_AnswerText> createState() => _AnswerTextState();
}

class _AnswerTextState extends State<_AnswerText> {
  static final _mark = RegExp(r'\[(\d+)\]');
  final _taps = <int, TapGestureRecognizer>{};
  Offset? _finger; // a screen reader taps without one

  @override
  void dispose() {
    for (final tap in _taps.values) {
      tap.dispose();
    }
    super.dispose();
  }

  /// The marks turn yellow when the sources of a new answer arrive.
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
    tween: Tween<double>(end: widget.message.citations.isEmpty ? 0 : 1),
    duration: motion(context, 320),
    builder: (context, yellow, _) =>
        SelectableText.rich(TextSpan(children: _spans(yellow)), style: Theme.of(context).textTheme.bodyLarge),
  );

  List<TextSpan> _spans(double yellow) {
    final text = widget.message.message;
    final citations = {for (final c in widget.message.citations) c.number: c};
    final colors = Theme.of(context).colorScheme;
    final markStyle = TextStyle(
      color: Color.lerp(colors.onSurface, colors.onMarker, yellow),
      backgroundColor: colors.marker.withValues(alpha: yellow),
      fontSize: 13,
      fontWeight: FontWeight.w600,
    );
    final spans = <TextSpan>[];
    var at = 0;
    for (final m in _mark.allMatches(text)) {
      final citation = citations[int.tryParse(m[1]!)];
      if (citation == null) continue;
      spans.add(TextSpan(text: text.substring(at, m.start)));
      spans.add(
        TextSpan(
          text: m[0],
          style: markStyle,
          recognizer: _taps.putIfAbsent(citation.number, TapGestureRecognizer.new)
            ..onTapDown = ((tap) => _finger = tap.globalPosition)
            ..onTapCancel = (() => _finger = null)
            ..onTap = () {
              widget.onCitation?.call(citation, _finger);
              _finger = null;
            },
        ),
      );
      at = m.end;
    }
    final rest = text.substring(at);
    final writing = widget.message.status == 'streaming' && !MediaQuery.disableAnimationsOf(context);
    return [...spans, if (writing) ...wetInk(rest, colors.onSurface) else TextSpan(text: rest)];
  }
}
