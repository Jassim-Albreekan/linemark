import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:linemark/Widgets/glyphs.dart';
import 'package:linemark/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// An icon of 96 x 96 in the middle of a picture of 128 x 128.
const _side = 128, _edge = 16;

void main() {
  final dark = buildTheme(Brightness.dark).colorScheme;

  Future<Uint8List> draw(Glyph glyph, double t, {double strength = 1, ColorScheme? theme}) async {
    final colors = theme ?? dark;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..translate(_edge.toDouble(), _edge.toDouble());
    GlyphPainter(
      glyph,
      AlwaysStoppedAnimation(t),
      ink: colors.primary.withValues(alpha: strength),
      marker: colors.marker,
      onMarker: colors.onMarker,
    ).paint(canvas, const Size.square(96));
    final image = await recorder.endRecording().toImage(_side, _side);
    return (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!.buffer.asUint8List();
  }

  int count(Uint8List picture, bool Function(int r, int g, int b, int a) like) {
    var n = 0;
    for (var i = 0; i < picture.length; i += 4) {
      if (like(picture[i], picture[i + 1], picture[i + 2], picture[i + 3])) n++;
    }
    return n;
  }

  int yellow(Uint8List p) => count(p, (r, g, b, a) => a > 128 && r > 200 && g > 160 && b < 110);
  int green(Uint8List p) => count(p, (r, g, b, a) => a > 128 && r < 180 && g > 180);

  for (final glyph in Glyph.values) {
    test('${glyph.name} is green with a yellow mark, and yellow when it is on', () async {
      final (rest, on) = (await draw(glyph, 0), await draw(glyph, 1));
      // A check only comes when something is done. Then it draws itself.
      glyph == Glyph.check ? expect(green(rest), 0) : expect(green(rest), greaterThan(300));
      if (glyph == Glyph.send || glyph == Glyph.status) return; // they have the colour of what they say
      if (glyph != Glyph.choice && glyph != Glyph.check) expect(yellow(rest), greaterThan(100));
      expect(yellow(on), greaterThan(yellow(rest) * 1.5));
      expect(yellow(on), greaterThan(400));
    });

    test('${glyph.name} stays in its field', () async {
      for (final t in [0.0, .25, .5, .75, 1.0]) {
        final picture = await draw(glyph, t);
        var outside = 0;
        for (var y = 0; y < _side; y++) {
          for (var x = 0; x < _side; x++) {
            final inside = x >= _edge && y >= _edge && x < _side - _edge && y < _side - _edge;
            if (!inside && picture[(y * _side + x) * 4 + 3] > 20) outside++;
          }
        }
        expect(outside, 0, reason: 'at $t');
      }
    });

    test('${glyph.name} is pale when it is off', () async {
      final picture = await draw(glyph, glyph == Glyph.check ? 1 : 0, strength: .3);
      expect(count(picture, (_, _, _, a) => a > 100), 0);
      expect(count(picture, (_, _, _, a) => a > 40), greaterThan(300));
    });
  }

  test('on light paper an icon that is on keeps its dark lines', () async {
    final light = buildTheme(Brightness.light).colorScheme;
    for (final glyph in Glyph.values) {
      final on = await draw(glyph, 1, theme: light);
      expect(count(on, (r, g, b, a) => a > 128 && r < 60 && g < 110), greaterThan(300), reason: glyph.name);
    }
  });

  test('no two icons look the same', () async {
    for (final t in [0.0, 1.0]) {
      final all = [for (final g in Glyph.values) (g, await draw(g, t))];
      for (final (i, (a, one)) in all.indexed) {
        for (final (b, other) in all.skip(i + 1)) {
          var different = 0;
          for (var p = 0; p < one.length; p += 4) {
            if ((one[p + 3] - other[p + 3]).abs() > 60 || (one[p] - other[p]).abs() > 60) different++;
          }
          expect(different, greaterThan(500), reason: '${a.name} and ${b.name} at $t');
        }
      }
    }
  });
}
