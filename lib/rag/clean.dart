import 'dart:math';
import 'dart:typed_data';

/// Prepares a photo of a page for the reader: no shadows, white paper, dark letters, a little less noise.
///
/// Takes four bytes a pixel (blue, green, red, alpha), gives one. Checked with eval/paper_reading.py.
Uint8List clean(Uint8List bgra, int width, int height) {
  final n = width * height;
  final gray = Uint8List(n);
  for (var i = 0, at = 0; i < n; i++, at += 4) {
    gray[i] = (bgra[at] * 29 + bgra[at + 1] * 150 + bgra[at + 2] * 77) >> 8;
  }

  // How bright the paper is: the brightest point around, because letters are thin.
  const step = 8;
  final columns = (width + step - 1) ~/ step, rows = (height + step - 1) ~/ step;
  var light = Uint8List(columns * rows);
  for (var y = 0; y < height; y++) {
    final row = y ~/ step * columns;
    for (var x = 0, i = y * width; x < width; x++, i++) {
      final cell = row + x ~/ step;
      if (gray[i] > light[cell]) light[cell] = gray[i];
    }
  }
  light = _around(light, columns, rows, 1, (values) => values.last);
  light = _around(light, columns, rows, 2, (values) => values[values.length ~/ 2]);

  final even = Uint8List(n);
  var darkest = 255, brightest = 0;
  for (var y = 0, i = 0; y < height; y++) {
    final v = ((y + .5) / step - .5).clamp(0.0, rows - 1.0);
    final top = v.floor(), low = min(top + 1, rows - 1), fy = v - top;
    for (var x = 0; x < width; x++, i++) {
      final u = ((x + .5) / step - .5).clamp(0.0, columns - 1.0);
      final left = u.floor(), right = min(left + 1, columns - 1), fx = u - left;
      final above = light[top * columns + left] * (1 - fx) + light[top * columns + right] * fx;
      final below = light[low * columns + left] * (1 - fx) + light[low * columns + right] * fx;
      final value = min(255, gray[i] * 255 ~/ max(1, above * (1 - fy) + below * fy));
      even[i] = value;
      if (value < darkest) darkest = value;
      if (value > brightest) brightest = value;
    }
  }
  if (brightest - darkest < 40) return even..fillRange(0, n, 255); // an empty page

  final stretched = [
    for (var v = 0; v < 256; v++) ((v - darkest) * 255 / (brightest - darkest)).round().clamp(0, 255),
  ];
  // A soft blur of .8 pixels takes away the noise of the camera.
  int smooth(int a, int b, int c, int d, int e) => (6 * (a + e) + 58 * (b + d) + 128 * c + 128) >> 8;
  final half = Uint8List(n);
  for (var y = 0; y < height; y++) {
    final row = y * width;
    int at(int x) => stretched[even[row + x.clamp(0, width - 1)]];
    for (var x = 0; x < width; x++) {
      half[row + x] = smooth(at(x - 2), at(x - 1), at(x), at(x + 1), at(x + 2));
    }
  }
  for (var y = 0; y < height; y++) {
    int row(int y) => y.clamp(0, height - 1) * width;
    final (a, b, c, d, e) = (row(y - 2), row(y - 1), row(y), row(y + 1), row(y + 2));
    for (var x = 0; x < width; x++) {
      even[c + x] = smooth(half[a + x], half[b + x], half[c + x], half[d + x], half[e + x]);
    }
  }
  return even;
}

/// Every value becomes one of its sorted neighbours.
Uint8List _around(Uint8List from, int columns, int rows, int reach, int Function(List<int> sorted) pick) {
  final to = Uint8List(from.length);
  for (var y = 0; y < rows; y++) {
    for (var x = 0; x < columns; x++) {
      final values = [
        for (var v = max(0, y - reach); v <= min(rows - 1, y + reach); v++)
          for (var u = max(0, x - reach); u <= min(columns - 1, x + reach); u++) from[v * columns + u],
      ]..sort();
      to[y * columns + x] = pick(values);
    }
  }
  return to;
}
