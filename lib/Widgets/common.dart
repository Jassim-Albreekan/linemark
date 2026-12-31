import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../Providers/api_exception.dart';
import '../theme.dart';
import 'glyphs.dart';
import 'line_icon.dart';
import '../words.dart';

/// The sentence the user reads for an error.
String messageOf(Object e, L10n words) => e is ApiException ? words.say(e.message) : words.didNotWork;

/// Shows a short message at the bottom.
void tell(ScaffoldMessengerState messenger, String text) =>
    messenger.showSnackBar(SnackBar(content: Text(text)));

/// Runs [action] and shows a message if it fails.
Future<void> tryOrTell(BuildContext context, Future<void> Function() action) async {
  final (messenger, words) = (ScaffoldMessenger.of(context), context.words);
  try {
    await action();
  } catch (e) {
    tell(messenger, messageOf(e, words));
  }
}

/// Asks before something that cannot be undone, or that costs time.
Future<bool> ask(
  BuildContext context, {
  String? title,
  required String text,
  required String no,
  required String yes,
}) async {
  final answer = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: title == null ? null : Text(title),
      content: Text(text),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(no)),
        TextButton(onPressed: () => Navigator.pop(context, true), child: Text(yes)),
      ],
    ),
  );
  return answer ?? false;
}

/// Asks before something is deleted for good.
Future<bool> askDelete(BuildContext context, {required String title, required String text}) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: Text(title),
      content: Text(text),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(context.words.cancel)),
        TextButton(
          onPressed: () {
            HapticFeedback.lightImpact();
            Navigator.pop(context, true);
          },
          style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
          child: Text(context.words.delete),
        ),
      ],
    ),
  );
  return yes ?? false;
}

Future<T?> openSheet<T>(BuildContext context, Widget sheet) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => sheet,
);

/// Something could not be loaded.
class Failure extends StatelessWidget {
  const Failure({super.key, required this.text, required this.onRetry});
  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
          Pressing(
            child: TextButton.icon(
              onPressed: onRetry,
              icon: const LineIcon(Glyph.retry),
              label: Text(context.words.tryAgain),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Keeps [child] in the middle, and never wider than a good line of text.
class ReadingWidth extends StatelessWidget {
  const ReadingWidth({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Center(
    heightFactor: 1,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: textWidth),
      child: child,
    ),
  );
}
