import 'dart:async';

import 'package:flutter/material.dart';

import '../Providers/ai_model.dart';
import '../Providers/chat_controller.dart';
import 'common.dart';
import 'movement.dart';
import 'glyphs.dart';
import 'line_icon.dart';
import '../words.dart';

/// Shows the chosen model and whether it is free. A tap opens the list.
class ModelButton extends StatelessWidget {
  const ModelButton({super.key, required this.controller});
  final ChatController controller;

  Future<void> _open(BuildContext context) {
    unawaited(controller.checkModels());
    return openSheet<void>(context, ModelSheet(controller: controller));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final model = controller.model;
      final colors = Theme.of(context).colorScheme;
      return Tooltip(
        message: context.words.chooseModel,
        child: WhileOpen(
          builder: (context, open, during) => Pressing(
            child: TextButton.icon(
              onPressed: () => during(() => _open(context)),
              style: TextButton.styleFrom(
                foregroundColor: colors.onSurface,
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              icon: LineIcon(Glyph.pen, active: open, color: colors.primary),
              label: Swap(
                up: true,
                alignment: AlignmentDirectional.centerStart,
                child: Text.rich(
                  key: ValueKey(model.id),
                  TextSpan(
                    text: model.name,
                    children: [
                      TextSpan(
                        text: ' ${context.words.say(model.price)}',
                        style: TextStyle(color: colors.onSurfaceVariant, fontWeight: FontWeight.w400),
                      ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// The list of AIs: what each costs, where it runs, and if it works right now.
class ModelSheet extends StatelessWidget {
  const ModelSheet({super.key, required this.controller});
  final ChatController controller;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: ListenableBuilder(
      listenable: controller,
      builder: (context, _) => ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(context.words.aiModel, style: Theme.of(context).textTheme.titleLarge),
          ),
          for (final m in controller.models)
            Pressing(
              enabled: m.available,
              child: ListTile(
                enabled: m.available,
                contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
                leading: LineIcon(
                  Glyph.choice,
                  active: m.id == controller.model.id,
                  label: m.id == controller.model.id ? context.words.chosen : null,
                ),
                title: Text(m.name),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Swap(
                      alignment: AlignmentDirectional.topStart,
                      child: _Status(controller.statusOf(m), key: ValueKey(controller.statusOf(m).text)),
                    ),
                    Text(context.words.say(m.note)),
                  ],
                ),
                trailing: _Price(free: m.free, text: context.words.say(m.price)),
                onTap: () {
                  controller.chooseModel(m);
                  Navigator.pop(context);
                },
              ),
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

/// A coloured dot and the same in words.
class _Status extends StatelessWidget {
  const _Status(this.status, {super.key});
  final AiStatus status;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = switch (status.ok) {
      true => colors.primary,
      false => colors.error,
      null => colors.onSurfaceVariant,
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 5),
          child: LineIcon(Glyph.status, size: 12, color: color),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            context.words.say(status.text),
            style: TextStyle(color: color, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}

class _Price extends StatelessWidget {
  const _Price({required this.free, required this.text});
  final bool free;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: free ? colors.primaryContainer : null,
        border: Border.all(color: free ? colors.primaryContainer : colors.outline),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Text(text, style: TextStyle(color: colors.onPrimaryContainer, fontSize: 13)),
      ),
    );
  }
}
