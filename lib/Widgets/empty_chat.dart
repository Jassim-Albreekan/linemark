import 'package:flutter/material.dart';

import '../Providers/chat_controller.dart';
import '../Providers/documents.dart';
import '../Providers/text_direction.dart';
import 'common.dart';
import 'movement.dart';
import 'glyphs.dart';
import 'line_icon.dart';
import '../words.dart';

/// The first thing in a new chat: a short question, and where to look for the answer.
class EmptyChat extends StatelessWidget {
  const EmptyChat({
    super.key,
    required this.chat,
    required this.documents,
    required this.onAdd,
    required this.onChoose,
  });

  final ChatController chat;
  final DocumentsController documents;
  final VoidCallback onAdd, onChoose;

  static const _shown = 3;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: documents,
    builder: (context, _) {
      final known = documents.documents != null;
      final ready = documents.ready;
      final newest = ready.take(_shown);
      final chosen = ready.skip(_shown).where((d) => chat.documentIds.contains(d.id));
      final text = Theme.of(context).textTheme;
      return Align(
        alignment: Alignment.bottomCenter, // near the question box and the thumb
        child: SingleChildScrollView(
          child: ReadingWidth(
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Appear(child: Text(context.words.whatToFind, style: text.headlineMedium)),
                  const SizedBox(height: 8),
                  Appear(
                    order: 1,
                    child: Text(
                      known && ready.isEmpty
                          ? context.words.emptyNoDocuments
                          : context.words.emptyWithDocuments,
                      style: text.bodyLarge,
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (known && ready.isEmpty)
                    Appear(
                      key: const ValueKey('add'),
                      order: 2,
                      child: Pressing(
                        child: FilledButton.icon(
                          onPressed: onAdd,
                          icon: const LineIcon(Glyph.upload),
                          label: Text(context.words.addDocument),
                        ),
                      ),
                    )
                  else if (known)
                    Appear(
                      order: 2,
                      child: Wrap(
                        spacing: 8,
                        children: [
                          _choice(context.words.allDocuments, chat.documentIds.isEmpty, const []),
                          for (final d in newest.followedBy(chosen.take(_shown)))
                            _choice(d.fileName, chat.documentIds.contains(d.id), [d.id]),
                          if (ready.length > _shown)
                            ActionChip(label: Text(context.words.moreChoices), onPressed: onChoose),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _choice(String label, bool selected, List<String> ids) => ChoiceChip(
    label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: directionOf(label)),
    selected: selected,
    onSelected: (_) => chat.setDocuments(ids),
  );
}
