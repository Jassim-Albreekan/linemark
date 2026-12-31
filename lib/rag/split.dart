import 'text.dart';

// The same rules as backend/app/ingestion/chunk.py. The numbers come from the measurements in docs/DECISIONS.md.
const passageTokens = 250;
const _overlapTokens = 38;
const _maxHeading = 200;
const _minFill = 0.25; // a heading starts a new passage once the current one is this full

/// A heading or a paragraph of a file.
class Block {
  Block(this.text, {this.page, this.heading = false, this.open = const {}});
  String text;
  final int? page;
  final bool heading;

  /// Which words, counted from 0, were read from a photo and not checked.
  final Set<int> open;
}

/// What the search finds: whole sentences, about [passageTokens] long.
class Passage {
  Passage(this.sentences, this.pages, this.heading, {Set<int>? open, this.paper = false}) : open = open ?? {};
  final List<String> sentences;
  final List<int?> pages; // one for each sentence
  String? heading;

  /// The sentences with a word or number that was read from a photo, and that nobody has checked.
  final Set<int> open;

  /// Whether it comes from a scan with the camera. Its photos are only on the phone that made it.
  final bool paper;

  String get content => sentences.join('\n');
}

/// A quick estimate: about 4 English letters or 2 Arabic letters per token.
int tokensIn(String text) {
  var ascii = 0, other = 0;
  for (final c in text.runes) {
    c < 128 ? ascii++ : other++;
  }
  return ascii ~/ 4 + other ~/ 2 + 1;
}

final _space = RegExp(r'\s+');
final _digitsAndSigns = RegExp(r'[!-@\[-`{-~]');

/// Never less than the real number: a model reads digits and signs one by one, for example in a price list.
int mostTokensIn(String text) => tokensIn(text) + _digitsAndSigns.allMatches(text).length;

final _end = RegExp(
  r'''(?<=[.!?؟؛।۔])["'”»)\]]*\s+|'''
  r'(?<=[。！？])[」』”）]*\s*', // Chinese and Japanese have no space here
);
final _notAnEnd = RegExp(
  r'^[\d٠-٩]{1,2}\.$|' // "1." in front of a list item
  r'(?:^|[\s(])(?:e\.g|i\.e|etc|no|nos|mr|mrs|ms|dr|eng|vs|art|sec|fig|approx|[A-Z]|د|م|أ)\.$',
  caseSensitive: false,
);
final _smallLetter = RegExp(r'\p{Ll}', unicode: true);

/// Cuts a text into sentences.
List<String> sentencesOf(String text) {
  text = text.trim();
  final out = <String>[];
  var start = 0;
  for (final m in _end.allMatches(text)) {
    // "gate no. 3", "e.g. cables" and "1. Equipment" are not the end of a sentence. Look at the last letters
    // only: a text without real ends would otherwise be read again and again.
    final from = m.start - 20 > start ? m.start - 20 : start;
    final tail = text.substring(from, m.start) + m[0]!.trimRight();
    if (_notAnEnd.hasMatch(tail) || _smallLetter.matchAsPrefix(text, m.end) != null) continue;
    out.add(text.substring(start, m.end).trim());
    start = m.end;
  }
  out.add(text.substring(start).trim());
  return [
    for (final s in out)
      if (s.isNotEmpty) ..._cutLong(s),
  ];
}

/// Text without punctuation can be endless. Cut it between words, so it still fits in a passage.
List<String> _cutLong(String sentence) {
  if (tokensIn(sentence) <= passageTokens) return [sentence];
  final pieces = <String>[];
  var words = <String>[];
  for (final word in squeeze(sentence).split(' ')) {
    final letters = word.runes.toList();
    for (var i = 0; i < letters.length; i += passageTokens) {
      final part = String.fromCharCodes(letters.skip(i).take(passageTokens));
      if (words.isNotEmpty && tokensIn([...words, part].join(' ')) > passageTokens) {
        pieces.add(words.join(' '));
        words = [];
      }
      words.add(part);
    }
  }
  return [...pieces, words.join(' ')];
}

/// [paper] is for a scan with the camera, see [Passage.paper].
List<Passage> split(List<Block> blocks, {bool paper = false}) {
  final passages = <Passage>[];
  var current = Passage([], [], null, paper: paper);
  var size = 0; // tokens in the current passage
  var fresh = 0; // sentences that are not overlap from the passage before
  String? heading;
  final headings = {
    for (final b in blocks)
      if (b.heading) b.text,
  };

  void close({required bool overlap}) {
    if (fresh > 0) passages.add(current);
    var keep = 0;
    if (overlap) {
      var used = 0;
      for (final s in current.sentences.reversed) {
        used += tokensIn(s);
        if (used > _overlapTokens) break;
        keep++;
      }
    }
    final n = current.sentences.length - keep;
    current = Passage(
      current.sentences.sublist(n),
      current.pages.sublist(n),
      heading,
      open: {
        for (final i in current.open)
          if (i >= n) i - n,
      },
      paper: paper,
    );
    size = current.sentences.fold(0, (sum, s) => sum + tokensIn(s));
    fresh = 0;
  }

  for (final (i, block) in blocks.indexed) {
    if (block.heading) {
      heading = String.fromCharCodes(
        block.text.runes.take(_maxHeading),
      ); // some files have whole paragraphs here
      // Start a new passage at a heading, unless the current one is still tiny.
      if (size >= passageTokens * _minFill) close(overlap: false);
    }
    final parts = block.heading && tokensIn(block.text) <= passageTokens
        ? [block.text]
        : sentencesOf(block.text);
    // Keep a heading together with the text after it.
    final ahead = block.heading && i + 1 < blocks.length
        ? tokensIn(sentencesOf(blocks[i + 1].text).first)
        : 0;
    var words = 0; // that came before in this block
    for (final part in parts) {
      if (fresh > 0 && size + tokensIn(part) + ahead > passageTokens) {
        close(overlap: !block.heading);
        if (size + tokensIn(part) > passageTokens) {
          // The overlap would not leave enough room.
          current = Passage([], [], heading, paper: paper);
          size = 0;
        }
      }
      // The section that the first real sentence belongs to.
      if (fresh == 0 || current.sentences.every(headings.contains)) current.heading = heading;
      if (block.open.isNotEmpty) {
        final end = words + _space.allMatches(part).length + 1;
        if (block.open.any((w) => w >= words && w < end)) current.open.add(current.sentences.length);
        words = end;
      }
      current.sentences.add(part);
      current.pages.add(block.page);
      size += tokensIn(part);
      fresh++;
    }
  }
  close(overlap: false);
  return passages;
}
