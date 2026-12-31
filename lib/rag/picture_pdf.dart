import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// The size of A4 in points, and the room above and below the picture on it.
const _width = 595, _height = 842, _margin = 36;

/// How high a picture may be, as a part of its width, so that it fits on a page.
const pageRatio = (_height - 2 * _margin) / _width;

/// A picture as a PDF keeps it. That is about a hundredth of its pixels, so many pages fit into the memory.
typedef Pressed = ({Uint8List data, int width, int height, List<int> paper});

Pressed pressed(Uint8List rgba, int width, int height) {
  final rgb = Uint8List(width * height * 3);
  for (var from = 0, to = 0; to < rgb.length; from += 4, to += 3) {
    // A PDF knows no clear pixels: there the paper goes on. The colours already have their share of the ink.
    final clear = 255 - rgba[from + 3];
    for (var c = 0; c < 3; c++) {
      rgb[to + c] = clear == 0 ? rgba[from + c] : rgba[from + c] + rgba[c] * clear ~/ 255;
    }
  }
  return (
    data: Uint8List.fromList(zlib.encode(rgb)),
    width: width,
    height: height,
    paper: rgba.sublist(0, 3),
  );
}

/// A PDF with one picture on each page. Every picture is as wide as the page.
///
/// The text cannot be selected: PDF needs its own fonts and joined letters for Arabic, the pictures have both.
Uint8List picturePdf(List<Pressed> pages) {
  final file = BytesBuilder(copy: false);
  final places = <int>[];
  void write(String text) => file.add(latin1.encode(text));
  void object(String head, [List<int>? stream]) {
    places.add(file.length);
    write('${places.length} 0 obj\n');
    if (stream == null) {
      write('<<$head>>');
    } else {
      write('<<$head/Length ${stream.length}>>stream\n');
      file.add(stream);
      write('\nendstream');
    }
    write('\nendobj\n');
  }

  write('%PDF-1.4\n%\xe2\xe3\xcf\xd3\n'); // the second line says that it is not only text
  object('/Type/Catalog/Pages 2 0 R');
  final kids = [for (var i = 0; i < pages.length; i++) '${3 + 3 * i} 0 R'].join(' ');
  object('/Type/Pages/Count ${pages.length}/Kids[$kids]');
  for (final (i, page) in pages.indexed) {
    final (:data, :width, :height, paper: colour) = page;
    final picture = 5 + 3 * i, high = _width * height / width;
    object(
      '/Type/Page/Parent 2 0 R/MediaBox[0 0 $_width $_height]/Contents ${picture - 1} 0 R'
      '/Resources<</XObject<</P $picture 0 R>>>>',
    );
    // The paper goes on around the picture.
    final paper = [for (final part in colour) (part / 255).toStringAsFixed(3)].join(' ');
    object(
      '',
      latin1.encode(
        '$paper rg 0 0 $_width $_height re f '
        'q $_width 0 0 ${high.toStringAsFixed(2)} 0 ${(_height - _margin - high).toStringAsFixed(2)} cm /P Do Q',
      ),
    );
    object(
      '/Type/XObject/Subtype/Image/Width $width/Height $height/ColorSpace/DeviceRGB/BitsPerComponent 8'
      '/Filter/FlateDecode',
      data,
    );
  }
  final table = file.length;
  write('xref\n0 ${places.length + 1}\n0000000000 65535 f \n');
  for (final place in places) {
    write('${'$place'.padLeft(10, '0')} 00000 n \n');
  }
  write('trailer<</Size ${places.length + 1}/Root 1 0 R>>\nstartxref\n$table\n%%EOF\n');
  return file.takeBytes();
}

/// Where a picture can be cut without cutting a line of text: the nearest row above [from] that has one colour, but not
/// above [atLeast]. Without one, the row that changes its colour least: inside a marked quote that is between two lines.
int quietRow(Uint8List rgba, int width, int from, int atLeast) {
  final pixels = Uint32List.sublistView(rgba);
  var best = from, fewest = width;
  for (var y = from; y >= atLeast; y--) {
    final row = y * width;
    var changes = 0;
    for (var x = 1; x < width && changes < fewest; x++) {
      if (pixels[row + x] != pixels[row + x - 1]) changes++;
    }
    if (changes < fewest) (best, fewest) = (y, changes);
    if (changes == 0) return y;
  }
  return best;
}
