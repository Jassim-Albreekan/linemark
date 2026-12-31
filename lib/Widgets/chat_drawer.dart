import 'package:flutter/material.dart';

import '../Providers/chat_controller.dart';
import '../Providers/chat_repository.dart';
import '../Providers/chats_model.dart';
import '../Providers/text_direction.dart';
import '../theme.dart';
import 'animated_rows.dart';
import 'brand.dart';
import 'common.dart';
import 'glyphs.dart';
import 'language_sweep.dart';
import 'line_icon.dart';
import '../words.dart';

/// How long ago a chat was used, such as "5 min".
String relativeTime(DateTime? time, L10n words, {DateTime? now}) {
  if (time == null) return words.now;
  final age = (now ?? DateTime.now()).difference(time);
  if (age.inMinutes < 1) return words.now;
  if (age.inHours < 1) return words.minutesAgo(age.inMinutes);
  if (age.inDays < 1) return words.hoursAgo(age.inHours);
  if (age.inDays == 1) return words.yesterday;
  if (age.inDays < 7) return words.daysAgo(age.inDays);
  return '${time.day}/${time.month}/${time.year}';
}

/// The chats, the documents and the sign-out.
class ChatDrawer extends StatelessWidget {
  const ChatDrawer({
    super.key,
    required this.controller,
    required this.onDocuments,
    required this.onSignOut,
    required this.onDeleteAccount,
    required this.onPrivacy,
    this.fixed = false,
  });

  final ChatController controller;
  final VoidCallback onDocuments, onSignOut, onDeleteAccount, onPrivacy;

  /// On wide screens it is a part of the page, so it never closes.
  final bool fixed;

  void _close(BuildContext context) {
    if (!fixed) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final panel = SafeArea(
      left: !context.rightToLeft,
      right: context.rightToLeft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: NotificationListener<ScrollEndNotification>(
              onNotification: (n) {
                if (n.metrics.extentAfter < 200) controller.loadMoreChats();
                return false;
              },
              // Its own Material, or the colour of the chosen chat is painted over Sign out.
              child: Material(
                type: MaterialType.transparency,
                clipBehavior: Clip.hardEdge,
                child: CustomScrollView(
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
                      sliver: SliverList.list(
                        children: [
                          const Padding(padding: EdgeInsetsDirectional.only(start: 4), child: AppTitle()),
                          const SizedBox(height: 16),
                          Pressing(
                            child: FilledButton.icon(
                              onPressed: () {
                                controller.newChat();
                                _close(context);
                              },
                              icon: const LineIcon(Glyph.newChat),
                              label: Text(context.words.newChat),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Pressing(
                            child: ListTile(
                              leading: const LineIcon(Glyph.documents),
                              title: Text(context.words.documents),
                              onTap: () {
                                _close(context);
                                onDocuments();
                              },
                            ),
                          ),
                          const LanguageSwitch(),
                          const SizedBox(height: 8),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Text(context.words.chats, style: Theme.of(context).textTheme.titleMedium),
                          ),
                        ],
                      ),
                    ),
                    ListenableBuilder(listenable: controller, builder: (context, _) => _list(context)),
                  ],
                ),
              ),
            ),
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
            child: Pressing(
              child: ListTile(
                leading: const LineIcon(Glyph.signOut),
                title: Text(context.words.signOut),
                contentPadding: const EdgeInsetsDirectional.only(start: 16),
                trailing: _Options(context.words.accountOptions, {
                  (Glyph.page, context.words.privacy): onPrivacy,
                  (Glyph.bin, context.words.deleteAccount): onDeleteAccount,
                }),
                onTap: onSignOut,
              ),
            ),
          ),
        ],
      ),
    );
    return fixed
        ? SizedBox(
            width: 304,
            child: Material(color: Theme.of(context).colorScheme.surface, child: panel),
          )
        : Drawer(child: panel);
  }

  Widget _list(BuildContext context) {
    final chats = controller.chats;
    final instead = controller.chatsFailed
        ? Failure(text: context.words.chatsNotLoaded, onRetry: controller.retryChats)
        : chats == null
        ? const Center(child: CircularProgressIndicator())
        : null;
    if (instead != null) {
      return SliverToBoxAdapter(
        child: Padding(padding: const EdgeInsets.all(16), child: instead),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      sliver: AnimatedRows(
        items: chats!,
        idOf: (chat) => chat.chatId,
        row: (context, chat) => _ChatRow(chat: chat, controller: controller, onOpened: () => _close(context)),
        empty: SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Center(child: Text(context.words.noChats, style: Theme.of(context).textTheme.bodyMedium)),
          ),
        ),
      ),
    );
  }
}

class _ChatRow extends StatelessWidget {
  const _ChatRow({required this.chat, required this.controller, required this.onOpened});

  final Chats chat;
  final ChatController controller;
  final VoidCallback onOpened;

  @override
  Widget build(BuildContext context) {
    final open = chat.chatId == controller.chatId;
    return TweenAnimationBuilder(
      tween: Tween(end: open ? 1.0 : 0.0),
      duration: motion(context, 320),
      curve: Curves.easeOutCubic,
      builder: (context, long, row) => CustomPaint(
        foregroundPainter: EdgeMark(
          long,
          Theme.of(context).colorScheme.marker,
          fromRight: context.rightToLeft,
        ),
        child: row,
      ),
      child: _row(context, open: open),
    );
  }

  Widget _row(BuildContext context, {required bool open}) {
    return ListTile(
      selected: open,
      contentPadding: const EdgeInsetsDirectional.only(start: 16),
      title: CrossedOut(
        child: Text(
          chatName(chat, context.words),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textDirection: directionOf(chatName(chat, context.words)),
          textAlign: context.startSide,
        ),
      ),
      subtitle: Text(relativeTime(chat.lastmessageTime, context.words)),
      trailing: _Options(context.words.chatOptions, {
        (Glyph.rename, context.words.rename): () => _rename(context),
        (Glyph.bin, context.words.delete): () => _delete(context),
      }),
      onTap: () {
        controller.openChat(chat.chatId);
        onOpened();
      },
    );
  }

  Future<void> _rename(BuildContext context) async {
    final title = await showDialog<String>(context: context, builder: (_) => _RenameDialog(chat.chatTitle));
    if (title != null) controller.renameChat(chat.chatId, title);
  }

  Future<void> _delete(BuildContext context) async {
    final yes = await askDelete(context, title: context.words.deleteChat, text: context.words.deleteChatText);
    if (yes && context.mounted) await tryOrTell(context, () => controller.deleteChat(chat.chatId));
  }
}

/// A marker stroke at the left edge of the open chat. It grows from the middle.
class EdgeMark extends CustomPainter {
  const EdgeMark(this.long, this.color, {this.fromRight = false});

  /// From 0 to 1.
  final double long;
  final Color color;
  final bool fromRight;

  @override
  void paint(Canvas canvas, Size size) {
    if (long == 0) return;
    canvas.mirror(size, fromRight);
    final half = (size.height / 2 - 14) * long, middle = size.height / 2;
    canvas.drawPath(
      Path()..addPolygon([
        Offset(0, middle - half - 2),
        Offset(5, middle - half + 2),
        Offset(5, middle + half + 2),
        Offset(0, middle + half - 2),
      ], true),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(EdgeMark old) => old.long != long || old.color != color;
}

/// The three dots at the end of a row, and what they offer.
class _Options extends StatefulWidget {
  const _Options(this.tooltip, this.choices);

  final String tooltip;
  final Map<(Glyph, String), VoidCallback> choices;

  @override
  State<_Options> createState() => _OptionsState();
}

class _OptionsState extends State<_Options> {
  bool _open = false;

  @override
  Widget build(BuildContext context) => Pressing(
    child: PopupMenuButton<VoidCallback>(
      tooltip: widget.tooltip,
      icon: LineIcon(Glyph.more, active: _open),
      onOpened: () => setState(() => _open = true),
      onCanceled: () => setState(() => _open = false),
      onSelected: (action) {
        setState(() => _open = false);
        action();
      },
      itemBuilder: (_) => [
        for (final MapEntry(key: (glyph, text), value: action) in widget.choices.entries)
          PopupMenuItem(value: action, child: _Option(glyph, text)),
      ],
    ),
  );
}

/// A line in such a menu.
class _Option extends StatelessWidget {
  const _Option(this.glyph, this.text);

  final Glyph glyph;
  final String text;

  @override
  Widget build(BuildContext context) => Pressing(
    child: Row(
      children: [
        LineIcon(glyph, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 12),
        Flexible(child: Text(text)),
      ],
    ),
  );
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog(this.title);
  final String title;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _text = TextEditingController(text: widget.title);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _text,
      builder: (context, _) {
        final clean = ChatRepository.cleanTitle(_text.text);
        return AlertDialog(
          scrollable: true, // the keyboard leaves little room on a phone held sideways
          title: Text(context.words.renameChat),
          content: TextField(
            controller: _text,
            autofocus: true,
            maxLength: ChatRepository.maxTitle,
            textDirection: directionOf(_text.text),
            decoration: InputDecoration(labelText: context.words.title),
            onSubmitted: (_) => clean == null ? null : Navigator.pop(context, clean),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(context.words.cancel)),
            TextButton(
              onPressed: clean == null ? null : () => Navigator.pop(context, clean),
              child: Text(context.words.save),
            ),
          ],
        );
      },
    );
  }
}
