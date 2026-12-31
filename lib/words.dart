import 'package:flutter/widgets.dart';

import 'l10n/l10n.dart';

export 'l10n/l10n.dart';

final L10n english = lookupL10n(const Locale('en')), arabic = lookupL10n(const Locale('ar'));

/// Short way to the texts: context.words.
extension Words on BuildContext {
  /// The texts in the language of the app. They are in lib/l10n.
  L10n get words => Localizations.of<L10n>(this, L10n) ?? english;
}

/// Messages that come from code without a screen, or from our Firebase function. There they are English sentences.
final _known = <String, String Function(L10n)>{for (final text in _messages) text(english): text};

final _withNumber = <RegExp, String Function(L10n, String)>{
  RegExp(r'^Available: (\d+) free questions? left today$'): (w, n) => w.freeQuestions(int.parse(n)),
  RegExp(r'^You reached the limit of (\d+) questions in an hour\. .+$'): (w, n) =>
      w.hourlyLimit(int.parse(n)),
  RegExp(r'^You reached the limit of (\d+) free online questions for today\. .+$'): (w, n) =>
      w.freeLimitToday(int.parse(n)),
  RegExp(r'^Working: about \$([\d.]+) left$'): (w, n) => w.workingLeft(n),
  RegExp(r'^You have (\d+) documents\. Delete one first\.$'): (w, n) => w.tooManyDocuments(int.parse(n)),
  RegExp(r'^This file has more than (\d+) pages\.$'): (w, n) => w.tooManyPages(int.parse(n)),
  RegExp(r'^More than (\d+) pages of this file are only pictures of text\.$'): (w, n) =>
      w.tooManyPictures(int.parse(n)),
  RegExp(r'^Needs one download of (.+)$'): (w, size) => w.needsDownloadOf(size),
  RegExp(r'^Not enough free storage\. The AI needs ([\d.]+) GB more\.$'): (w, gb) => w.notEnoughStorage(gb),
};

/// Translates messages that come from code or from the function.
extension Say on L10n {
  /// A [message] in this language. One that nobody translated becomes a general sentence.
  String say(String message) {
    if (localeName == 'en') return message;
    if (_known[message] case final text?) return text(this);
    for (final MapEntry(key: pattern, value: text) in _withNumber.entries) {
      if (pattern.firstMatch(message) case final m?) return text(this, m[1]!);
    }
    return wentWrong;
  }
}

final _messages = <String Function(L10n)>[
  (w) => w.offline,
  (w) => w.fileTooLarge,
  (w) => w.needsSearchAi,
  (w) => w.needsFreeAi,
  (w) => w.needsPhoneAi,
  (w) => w.alreadyAdded,
  (w) => w.otherFile,
  (w) => w.notProcessed,
  (w) => w.documentDeleted,
  (w) => w.scannerMissing,
  (w) => w.scannerCamera,
  (w) => w.hasPassword,
  (w) => w.tooMuchText,
  (w) => w.noText,
  (w) => w.wrongType,
  (w) => w.damaged,
  (w) => w.onlineNotSetUp,
  (w) => w.serverProblem,
  (w) => w.downloadStopped,
  (w) => w.appClosed,
  (w) => w.aiNotStarted,
  (w) => w.phoneAiProblem,
  (w) => w.noAnswerGiven,
  (w) => w.tooLittleMemory,
  (w) => w.gemmaNote,
  (w) => w.openRouterNote,
  (w) => w.openAiNote,
  (w) => w.checking,
  (w) => w.notOnPhone,
  (w) => w.always,
  (w) => w.notSetUp,
  (w) => w.notReachable,
  (w) => w.rechargeNeeded,
  (w) => w.limitToday,
  (w) => w.available,
  (w) => w.badRequest,
  (w) => w.signInExpired,
  (w) => w.verifyFirst,
  (w) => w.notFound,
  (w) => w.freeLimitTomorrow,
  (w) => w.aiRefused,
  (w) => w.answerTooLong,
  (w) => w.openAiBusy,
  (w) => w.freeNoAnswer,
  (w) => w.freeBusy,
  (w) => w.noCredit,
  (w) => w.openAiKey,
  (w) => w.openAiNotSetUp,
  (w) => w.freeNotWorking,
  (w) => w.freeNotSetUp,
  (w) => w.openAiUnavailable,
  (w) => w.budgetReached,
  (w) => w.paidLimitToday,
  (w) => w.tooManyCalls,
  (w) => w.wentWrong,
  (w) => w.fileNotRead,
  (w) => w.answerFailed,
  (w) => w.didNotWork,
  (w) => w.free,
  (w) => w.paid,
];
