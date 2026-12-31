import 'dart:async';
import 'dart:ffi' hide Size;
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui';

import 'package:ffi/ffi.dart';
import 'package:pdfium_flutter/pdfium_flutter.dart';

import 'read_file.dart';
import 'read_pdf.dart';

/// A [Row] whose boxes are parts of the page from 0 to 1, counted from the top left.
typedef Printed = Row;

Future<void> _last = Future.value();

/// Nobody needs this work any more.
class NotWanted implements Exception {
  const NotWanted();
}

/// Does [work] away from the screen. PDFium breaks when two threads use it, so there is only one at a time.
///
/// Before its turn comes, [wanted] is asked. If it says no, this throws [NotWanted]: whoever runs through 300 small pages
/// must not wait for all of them.
Future<T> onPdf<T>(T Function() work, {bool Function()? wanted}) {
  final done = Completer<T>();
  // The queue belongs to the whole app, not to the zone of the one who asks: a test ends, the queue does not.
  Zone.root.run(() {
    _last = _last.then((_) async {
      try {
        if (!(wanted?.call() ?? true)) throw const NotWanted();
        done.complete(await Isolate.run(work));
      } catch (e, trace) {
        done.completeError(e, trace);
      }
    });
  });
  return done.future;
}

T _open<T>(String path, T Function(PDFium pdfium, FPDF_DOCUMENT document, Arena arena) use) => using((arena) {
  final pdfium = getPdfium()..FPDF_InitLibrary();
  final document = pdfium.FPDF_LoadDocument(path.toNativeUtf8(allocator: arena).cast(), nullptr);
  if (document == nullptr) throw const BadFile('unreadable_file');
  try {
    return use(pdfium, document, arena);
  } finally {
    pdfium.FPDF_CloseDocument(document);
  }
});

T _openPage<T>(String path, int page, T Function(PDFium pdfium, FPDF_PAGE page, Arena arena) use) =>
    _open(path, (pdfium, document, arena) {
      final p = pdfium.FPDF_LoadPage(document, page - 1);
      if (p == nullptr) throw const BadFile('unreadable_file');
      try {
        return use(pdfium, p, arena);
      } finally {
        pdfium.FPDF_ClosePage(p);
      }
    });

/// The size of every page, as it is seen.
List<Size> pageSizes(String path) => _open(path, (pdfium, document, arena) {
  final size = arena<FS_SIZEF>();
  return [
    for (var i = 0; i < pdfium.FPDF_GetPageCount(document); i++)
      pdfium.FPDF_GetPageSizeByIndexF(document, i, size) == 0
          ? throw const BadFile('unreadable_file')
          : Size(size.ref.width, size.ref.height),
  ];
});

/// Draws a [page], which counts from 1, [width] pixels wide. The pixels are blue, green, red, alpha.
({Uint8List pixels, int width, int height}) drawPage(String path, int page, int width) => _openPage(
  path,
  page,
  (pdfium, p, arena) {
    final height = (width * pdfium.FPDF_GetPageHeightF(p) / pdfium.FPDF_GetPageWidthF(p)).round().clamp(
      1,
      4 * width,
    );
    final memory = arena<Uint8>(width * height * 4);
    final bitmap = pdfium.FPDFBitmap_CreateEx(width, height, FPDFBitmap_BGRA, memory.cast(), width * 4);
    if (bitmap == nullptr) throw const BadFile('unreadable_file');
    try {
      pdfium
        ..FPDFBitmap_FillRect(bitmap, 0, 0, width, height, 0xffffffff)
        ..FPDF_RenderPageBitmap(bitmap, p, 0, 0, width, height, 0, FPDF_ANNOT);
    } finally {
      pdfium.FPDFBitmap_Destroy(bitmap);
    }
    return (pixels: Uint8List.fromList(memory.asTypedList(width * height * 4)), width: width, height: height);
  },
);

/// The printed rows of a [page] in reading order, with the place of every word.
List<Printed> rowsOf(String path, int page) => _openPage(path, page, (pdfium, p, arena) {
  const whole = 100000;
  final x = arena<Int>(), y = arena<Int>();
  Offset seen(double left, double top) {
    pdfium.FPDF_PageToDevice(p, 0, 0, whole, whole, 0, left, top, x, y);
    return Offset((x.value / whole).clamp(0, 1), (y.value / whole).clamp(0, 1));
  }

  return [
    for (final line in pageLines(pdfium, p, maxTextChars, arena))
      for (final row in line.rows)
        (
          text: row.text,
          words: [for (final b in row.words) Rect.fromPoints(seen(b.left, b.top), seen(b.right, b.bottom))],
        ),
  ];
});

final _notLetter = RegExp(r'[^\p{L}\p{N}]', unicode: true);

/// Where a [quote] stands: one box for each row. Null if it is not there, or if it is there more than once and the
/// sentence [before] it does not say which one is meant.
List<Rect>? findLine(List<Printed> rows, String quote, {String before = ''}) {
  // Only letters and digits count: a row can end with a hyphen, and spaces differ.
  final all = StringBuffer();
  final words = <(int, Rect, int, int)>[]; // the row, the box, and the letters from and to
  for (final (i, row) in rows.indexed) {
    for (final (n, word) in row.text.split(' ').indexed) {
      final from = all.length;
      all.write(word.replaceAll(_notLetter, ''));
      if (all.length > from) words.add((i, row.words[n], from, all.length));
    }
  }
  final page = all.toString(), wanted = quote.replaceAll(_notLetter, '');
  if (wanted.isEmpty) return null;
  final starts = {for (final w in words) w.$3}, ends = {for (final w in words) w.$4};
  var places = [
    for (var at = page.indexOf(wanted); at >= 0; at = page.indexOf(wanted, at + 1))
      if (starts.contains(at) && ends.contains(at + wanted.length)) at,
  ];
  if (places.length > 1) {
    final ahead = before.replaceAll(_notLetter, '');
    places = [
      if (ahead.isNotEmpty)
        for (final at in places)
          if (page.substring(0, at).endsWith(ahead)) at,
    ];
  }
  if (places.length != 1) return null;
  final boxes = <int, Rect>{};
  for (final (row, box, from, to) in words) {
    if (from >= places.single && to <= places.single + wanted.length) {
      boxes.update(row, (b) => b.expandToInclude(box), ifAbsent: () => box);
    }
  }
  return [...boxes.values];
}
