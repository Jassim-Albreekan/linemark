import 'dart:math';
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../theme.dart';

/// Draws one icon on a field of 24 x 24. [t] is 0 at rest and 1 when the icon is on.
typedef Draw = void Function(Pen pen, double t);

/// The icons of the app. All are made of the two parts of the logo: cut paper in green, and a marker stroke in yellow.
///
/// Each has two shapes. When it is on, the marker has run over it.
enum Glyph {
  menu(_menu),
  back(_back),
  newChat(_newChat),
  documents(_documents),
  upload(_upload),
  pen(_pen),
  microphone(_microphone),
  send(_send),
  speaker(_speaker),
  copy(_copy),
  retry(_retry),
  web(_web),
  choice(_choice),
  check(_checkMark),
  signOut(_signOut),
  more(_more),
  eye(_eye),
  mail(_mail),
  download(_download),
  bin(_bin),
  rename(_rename),
  status(_status),
  language(_language),
  page(_page),
  text(_text),
  scan(_scan),
  share(_share);

  const Glyph(this.draw);

  final Draw draw;

  /// Whether it points to a side, or shows lines of text. Then it is mirrored in Arabic.
  bool get turns => switch (this) {
    menu || back || newChat || documents || signOut || speaker || rename || more || page || text => true,
    _ => false,
  };
}

/// Draws the parts of an icon: first in green, and then once more where the marker has already been.
class Pen {
  Pen._(
    this._canvas, {
    required this.ink,
    required this.onMarker,
    required this.marker,
    required this.marked,
  });

  final Canvas _canvas;
  final Color ink, marker, onMarker;

  /// Whether this is the second time.
  final bool marked;

  /// The edge of what is marked. Yellow cannot be seen on a light ground, so there the line stays as it was.
  late final Color _edge = ink.computeLuminance() < .2 ? ink : marker;

  /// The last page. What is drawn on it when it is marked must be dark.
  Path? _page;

  static const width = 1.7;

  Paint _line(Color color, [double width = width]) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeJoin = StrokeJoin.miter;

  void _paper(Path path, {required Color fill, required Color edge}) => _canvas
    ..drawPath(path, Paint()..blendMode = BlendMode.clear) // paper hides what is behind it
    ..drawPath(path, Paint()..color = fill)
    ..drawPath(path, _line(edge));

  /// Cut paper that the marker runs over.
  void page(Path path) {
    _page = path;
    marked
        ? _paper(path, fill: marker, edge: _edge)
        : _paper(path, fill: ink.withValues(alpha: .2), edge: ink);
  }

  /// Cut paper that stays green.
  void back(Path path) => _paper(path, fill: ink.withValues(alpha: .1), edge: ink);

  /// On a marked page [draw] works in dark, and next to it in [beside].
  void _on(Color beside, void Function(Color) draw) {
    draw(beside);
    if (!marked || _page == null) return;
    _canvas
      ..save()
      ..clipPath(_page!);
    draw(onMarker);
    _canvas.restore();
  }

  /// A green line.
  void line(Path path, [double width = width]) =>
      _on(ink, (color) => _canvas.drawPath(path, _line(color, width)));

  /// A line that is green at rest, and yellow when it is on.
  void trail(Path path, [double width = width]) =>
      _on(marked ? _edge : ink, (color) => _canvas.drawPath(path, _line(color, width)));

  /// A yellow stroke. Its end is slanted, like the foot of the logo.
  void mark(Offset from, Offset to, [double width = 3]) {
    final way = to - from;
    if (way.distance < .2) return;
    final ahead = way / way.distance * width * .3, side = Offset(ahead.dy, -ahead.dx) / .6;
    blot(_shape([from + side, to + side + ahead, to - side - ahead, from - side]));
  }

  /// A yellow shape.
  void blot(Path path) => _on(marker, (color) => _canvas.drawPath(path, Paint()..color = color));

  /// A yellow line that is not straight.
  void bow(Path path, [double width = 2.2]) =>
      _on(marker, (color) => _canvas.drawPath(path, _line(color, width)));

  /// A shape that is full of the green, such as the arrow of the send button.
  void solid(Path path) => _canvas.drawPath(path, Paint()..color = ink);
}

/// Paints a [glyph] in the state that [time] says.
class GlyphPainter extends CustomPainter {
  GlyphPainter(
    this.glyph,
    this.time, {
    required this.ink,
    required this.marker,
    required this.onMarker,
    bool mirrored = false,
  }) : mirrored = mirrored && glyph.turns,
       super(repaint: time);

  final bool mirrored;

  final Glyph glyph;
  final Animation<double> time;
  final Color ink, marker, onMarker;

  @override
  void paint(Canvas canvas, Size size) {
    final t = time.value;
    Pen pen({required bool marked}) =>
        Pen._(canvas, ink: ink.withValues(alpha: 1), marker: marker, onMarker: onMarker, marked: marked);
    canvas
      ..save()
      ..mirror(size, mirrored)
      ..scale(size.width / 24)
      // One layer for all, so that an icon that is off gets pale as a whole.
      ..saveLayer(const Rect.fromLTRB(-4, -4, 28, 28), Paint()..color = ink);
    glyph.draw(pen(marked: false), t);
    if (t > 0) {
      final edge = lerpDouble(-6, 30, t)!;
      canvas.clipPath(
        _shape([const Offset(-4, -4), Offset(edge + 4, -4), Offset(edge - 4, 28), const Offset(-4, 28)]),
      );
      glyph.draw(pen(marked: true), t);
    }
    canvas
      ..restore()
      ..restore();
  }

  @override
  bool shouldRepaint(GlyphPainter old) =>
      old.glyph != glyph ||
      old.time != time ||
      old.mirrored != mirrored ||
      old.ink != ink ||
      old.marker != marker ||
      old.onMarker != onMarker;
}

/// Helpers for drawing: a closed shape, an open line, and a point between two values.
Path _shape(List<Offset> points) => Path()..addPolygon(points, true);
Path _way(List<Offset> points) => Path()..addPolygon(points, false);

double _mid(double a, double b, double t) => lerpDouble(a, b, t)!;

/// The part of [t] between [begin] and [end], from 0 to 1.
double _part(double t, double begin, double end) => ((t - begin) / (end - begin)).clamp(0, 1);

/// A page with the cut corner of the logo.
Path _cut(double left, double top, double right, double bottom, [double cut = 4]) => _shape([
  Offset(left, top),
  Offset(right - cut, top),
  Offset(right, top + cut),
  Offset(right, bottom),
  Offset(left, bottom),
]);

/// A check, as far as it is written.
Path _check(Offset a, Offset b, Offset c, double t) {
  final first = min(1.0, t / .4), second = max(0.0, (t - .4) / .6);
  return _way([a, Offset.lerp(a, b, first)!, if (second > 0) Offset.lerp(b, c, second)!]);
}

/// Every point of [a] on its way to the same point of [b].
List<Offset> _morph(List<Offset> a, List<Offset> b, double t) => [
  for (final (i, p) in a.indexed) Offset.lerp(p, b[i], t)!,
];

/// A shape turned around a point.
Path _turned(Path path, Offset around, double angle) => path.transform(
  (Matrix4.translationValues(around.dx, around.dy, 0)
        ..rotateZ(angle)
        ..translateByDouble(-around.dx, -around.dy, 0, 1))
      .storage,
);

/// Three lines of text. The marked one becomes the open panel.
void _menu(Pen pen, double t) {
  pen
    ..line(_way([Offset(_mid(3.5, 14.5, t), 6), const Offset(20.5, 6)]), 2)
    ..line(_way([Offset(_mid(3.5, 14.5, t), 18), Offset(_mid(16, 18.5, t), 18)]), 2);
  if (t > .3) pen.line(_way([const Offset(14.5, 12), Offset(_mid(14.5, 20.5, _part(t, .3, 1)), 12)]), 2);
  pen.blot(
    _shape(
      _morph(
        const [Offset(3.5, 10), Offset(18.2, 10), Offset(17, 14), Offset(3.5, 14)],
        const [Offset(3, 4), Offset(11.5, 4), Offset(11.5, 20), Offset(3, 20)],
        t,
      ),
    ),
  );
}

/// The icons. Each one draws itself for t from 0 (off) to 1 (on).
void _back(Pen pen, double t) {
  final x = _mid(4, 2.5, t);
  pen
    ..mark(Offset(x + 2, 12), Offset(_mid(20, 15.5, t), 12), _mid(3.2, 4.4, t))
    ..trail(_way([Offset(x + 7, 4.5), Offset(x, 12), Offset(x + 7, 19.5)]), 2.2);
}

/// A bubble that is cut from paper.
void _newChat(Pen pen, double t) {
  const c = Offset(12, 10.5);
  pen.page(
    _shape(const [
      Offset(3, 3.5),
      Offset(16.5, 3.5),
      Offset(21, 8),
      Offset(21, 17.5),
      Offset(11.5, 17.5),
      Offset(6.5, 21.5),
      Offset(6.5, 17.5),
      Offset(3, 17.5),
    ]),
  );
  for (final angle in [0.0, pi / 2]) {
    final way = Offset.fromDirection(angle + t * pi / 2, 4.2);
    pen.mark(c - way, c + way, 2.6);
  }
}

/// A folder. Its page comes out.
void _documents(Pen pen, double t) {
  final top = _mid(9.4, 1.6, t), low = _mid(9.5, 11.5, t);
  pen
    ..back(
      _shape(const [
        Offset(2.5, 20.5),
        Offset(2.5, 4.5),
        Offset(8.5, 4.5),
        Offset(10.5, 7),
        Offset(21.5, 7),
        Offset(21.5, 20.5),
      ]),
    )
    ..page(_cut(6, top, 18, low + .1, min(3.5, low - top)));
  if (t > .4) {
    pen
      ..line(_way([Offset(8.5, top + 4), Offset(_mid(8.5, 13, _part(t, .4, .8)), top + 4)]))
      ..line(_way([Offset(8.5, top + 7), Offset(_mid(8.5, 15.5, _part(t, .6, 1)), top + 7)]));
  }
  pen
    ..back(_shape([Offset(2.5, low), Offset(21.5, low), const Offset(21.5, 20.5), const Offset(2.5, 20.5)]))
    ..mark(Offset(6, _mid(15.2, 16.2, t)), Offset(_mid(13.5, 10, t), _mid(15.2, 16.2, t)));
}

void _upload(Pen pen, double t) {
  final up = _mid(0, -6.8, t);
  pen
    ..page(_cut(4, 5.5, 20, 21.5, 4.5))
    ..mark(Offset(12, 18.8 + up), Offset(12, 11.5 + up), 2.8)
    ..line(_way([Offset(7.8, 13.4 + up), Offset(12, 9.2 + up), Offset(16.2, 13.4 + up)]), 2);
}

/// The pen that writes the answers: a text marker.
void _pen(Pen pen, double t) {
  final foot = Offset(_mid(12, 8.2, t), _mid(21, 18.4, t)), angle = t * pi / 5.4;
  Path part(List<Offset> points) => _turned(_shape([for (final p in points) p + foot]), foot, angle);
  if (t > 0) pen.mark(const Offset(2.5, 20.6), Offset(_mid(2.5, 20.5, _part(t, .25, 1)), 20.6), 2.8);
  pen
    ..blot(part(const [Offset(-2, -5.5), Offset(2, -5.5), Offset(2, -2), Offset(-2, 0)]))
    ..page(
      part(const [
        Offset(-3.6, -18),
        Offset(3.6, -18),
        Offset(3.6, -9),
        Offset(2.2, -5),
        Offset(-2.2, -5),
        Offset(-3.6, -9),
      ]),
    )
    ..line(_turned(_way([foot + const Offset(-3.6, -9), foot + const Offset(3.6, -9)]), foot, angle))
    ..line(_turned(_way([foot + const Offset(0, -16), foot + const Offset(0, -11.5)]), foot, angle));
}

void _microphone(Pen pen, double t) {
  for (final side in [-1.0, 1.0]) {
    Offset at(double x, double y) => Offset(12 + side * x, y);
    pen.trail(
      _way(
        _morph(
          [at(7.5, 9.5), at(7.5, 13), at(4, 17), at(0, 17)],
          [at(8.7, 8), at(8.7, 10.5), at(8.7, 13.5), at(8.7, 16)],
          t,
        ),
      ),
      _mid(1.7, 2, t),
    );
  }
  pen
    ..line(_way([Offset(12, _mid(17, 14, t)), Offset(12, _mid(21, 14, t))]))
    ..line(_way([Offset(_mid(8, 12, t), _mid(21, 14, t)), Offset(_mid(16, 12, t), _mid(21, 14, t))]))
    ..page(
      _shape(
        _morph(
          const [
            Offset(10, 2.5),
            Offset(14, 2.5),
            Offset(16, 4.8),
            Offset(16, 12),
            Offset(14, 14.2),
            Offset(10, 14.2),
            Offset(8, 12),
            Offset(8, 4.8),
          ],
          const [
            Offset(6.5, 6.5),
            Offset(13.5, 6.5),
            Offset(17.5, 10.5),
            Offset(17.5, 17.5),
            Offset(15, 17.5),
            Offset(9, 17.5),
            Offset(6.5, 17.5),
            Offset(6.5, 12),
          ],
          t,
        ),
      ),
    )
    ..mark(const Offset(9.6, 8.3), Offset(_mid(13.8, 9.6, min(1, t * 2)), 8.3), 2.8);
}

void _send(Pen pen, double t) => pen.solid(
  _shape(
    _morph(
      const [
        Offset(12, 3),
        Offset(20, 11.6),
        Offset(14, 11.6),
        Offset(14, 20.5),
        Offset(10, 20.5),
        Offset(10, 11.6),
        Offset(4, 11.6),
      ],
      const [
        Offset(14, 6),
        Offset(18, 10),
        Offset(18, 14),
        Offset(18, 18),
        Offset(6, 18),
        Offset(6, 12),
        Offset(6, 6),
      ],
      t,
    ),
  ),
);

void _speaker(Pen pen, double t) {
  Path wave(double x, double high) =>
      _way([Offset(x, 12 - high), Offset(x + high * .45, 12), Offset(x, 12 + high)]);
  pen
    ..page(
      _shape(
        _morph(
          const [
            Offset(2.5, 8.8),
            Offset(7, 8.8),
            Offset(12.5, 4),
            Offset(12.5, 20),
            Offset(7, 15.2),
            Offset(2.5, 15.2),
          ],
          const [
            Offset(2.5, 7),
            Offset(9, 7),
            Offset(12.5, 10.5),
            Offset(12.5, 17),
            Offset(7, 17),
            Offset(2.5, 17),
          ],
          t,
        ),
      ),
    )
    ..bow(wave(15.5, 3.6));
  if (t > .3) pen.bow(wave(_mid(15.5, 18.6, _part(t, .3, 1)), _mid(3.6, 6.8, _part(t, .3, 1))));
}

void _copy(Pen pen, double t) {
  pen
    ..back(_cut(_mid(8.5, 9.5, t), 2.5, _mid(20, 21, t), 15.5, 3.5))
    ..page(_cut(3.5, 7.5, 15.5, 21.5, 3.5));
  if (t < .5) {
    pen
      ..line(_way([const Offset(6.2, 12.5), Offset(_mid(10.5, 6.2, t * 2), 12.5)]))
      ..mark(const Offset(6.2, 16.8), Offset(_mid(12, 6.2, t * 2), 16.8), 2.8);
  }
  if (t > .4) {
    pen.line(
      _check(const Offset(6.2, 14.8), const Offset(8.8, 17.6), const Offset(13, 11.8), _part(t, .4, 1)),
      2.2,
    );
  }
}

/// A round arrow that turns once.
void _retry(Pen pen, double t) {
  const c = Offset(12, 12.5), r = 7.8;
  final start = -pi * .3 + t * 2 * pi, round = _mid(1.6, 1.72, t) * pi;
  final tip = c + Offset.fromDirection(start, r);
  final ahead = Offset.fromDirection(start - pi / 2), out = Offset.fromDirection(start);
  pen
    ..trail(Path()..addArc(Rect.fromCircle(center: c, radius: r), start, round), _mid(2, 3, t))
    ..blot(_shape([tip + ahead * 5, tip + out * 3.4 - ahead * 1.2, tip - out * 3.8 - ahead * 1.2]));
}

/// A globe that turns.
void _web(Pen pen, double t) {
  const c = Offset(12, 12), r = 9.3;
  pen.page(Path()..addOval(Rect.fromCircle(center: c, radius: r)));
  for (final far in const [-90, -45, 0, 45]) {
    final x = r * sin((far + 45 * t) * pi / 180);
    if (x.abs() > r - .5) continue;
    pen.line(
      Path()
        ..moveTo(12, 12 - r)
        ..quadraticBezierTo(12 + x * 2, 12, 12, 12 + r),
      1.4,
    );
  }
  pen.mark(const Offset(3, 12), const Offset(20.2, 12), 2.8);
}

/// An empty slip, and one that is chosen.
void _choice(Pen pen, double t) {
  pen.page(_cut(4, 4, 20, 20, 4.5));
  if (t > .4) {
    pen.line(
      _check(const Offset(7.5, 12.3), const Offset(11, 16), const Offset(16.6, 8.6), _part(t, .4, 1)),
      2.4,
    );
  }
}

/// A check that is written with the marker. It has no shape at rest.
void _checkMark(Pen pen, double t) {
  if (t > 0) pen.trail(_check(const Offset(3, 12.5), const Offset(9.5, 19), const Offset(21, 5), t), 4);
}

void _signOut(Pen pen, double t) {
  final x = _mid(0, 3.4, t);
  pen
    ..page(_cut(3.5, 2.5, 14.5, 21.5, 3.5))
    ..mark(Offset(7.5 + x, 12), Offset(17 + x, 12))
    ..trail(_way([Offset(14.3 + x, 7.6), Offset(18.3 + x, 12), Offset(14.3 + x, 16.4)]), 2.2);
}

/// Three short lines that grow into a menu.
void _more(Pen pen, double t) {
  final left = _mid(10, 3.5, t);
  pen
    ..line(_way([Offset(left, 5.5), Offset(_mid(14, 20.5, t), 5.5)]), _mid(2.6, 2.2, t))
    ..mark(Offset(left, 12), Offset(_mid(13.6, 19.5, t), 12), _mid(3, 5, t))
    ..line(_way([Offset(left, 18.5), Offset(_mid(14, 16.5, t), 18.5)]), _mid(2.6, 2.2, t));
}

void _eye(Pen pen, double t) {
  final high = _mid(17.5, 1, t), low = _mid(17.5, 23, t);
  Path lid(double y) => Path()
    ..moveTo(2, 11 + t)
    ..quadraticBezierTo(12, y, 22, 11 + t);
  if (t < 1) {
    for (final (x, way) in const [(6.4, -1.6), (12.0, 0.0), (17.6, 1.6)]) {
      final y = x == 12 ? 14.2 : 13.2, long = 3.6 * (1 - t);
      pen.line(_way([Offset(x, y), Offset(x + way * (1 - t), y + long)]));
    }
    pen.mark(const Offset(7, 20.8), Offset(_mid(16.5, 7, t), 20.8), 2.6);
  }
  if (t < .08) return pen.line(lid(high), 2);
  pen
    ..page(
      lid(high)
        ..quadraticBezierTo(12, low, 2, 11 + t)
        ..close(),
    )
    ..line(Path()..addOval(Rect.fromCircle(center: const Offset(12, 12), radius: 3.2 * t)), 2.4);
}

void _mail(Pen pen, double t) {
  final tip = _mid(14, 2.4, t);
  final flap = _shape([const Offset(3.4, 8), Offset(12, tip), const Offset(20.6, 8)]);
  pen.back(_shape(const [Offset(3.4, 8), Offset(20.6, 8), Offset(20.6, 21), Offset(3.4, 21)]));
  if (tip < 8) pen.back(flap);
  if (t > .3) {
    final top = _mid(12, 3.8, _part(t, .3, 1));
    pen
      ..page(_cut(5.5, top, 18.5, 14, min(3.5, 14 - top)))
      ..line(_way([Offset(8, top + 4), Offset(13, top + 4)]));
  }
  pen
    ..back(_shape(const [Offset(3.4, 8), Offset(12, 15), Offset(20.6, 8), Offset(20.6, 21), Offset(3.4, 21)]))
    ..mark(const Offset(6, 18.2), Offset(_mid(12, 16, t), 18.2), 2.4);
  if (tip >= 8) pen.back(flap);
}

/// An arrow that lands in a tray.
void _download(Pen pen, double t) {
  final y = _mid(0, 4, t);
  pen
    ..page(
      _shape(const [
        Offset(2.5, 14),
        Offset(7, 14),
        Offset(9, 17),
        Offset(15, 17),
        Offset(17, 14),
        Offset(21.5, 14),
        Offset(21.5, 21.5),
        Offset(2.5, 21.5),
      ]),
    )
    ..mark(Offset(12, 2 + y), Offset(12, 10.5 + y))
    ..trail(_way([Offset(7.4, 7.6 + y), Offset(12, 12.4 + y), Offset(16.6, 7.6 + y)]), 2.2);
}

void _bin(Pen pen, double t) {
  const hinge = Offset(4, 7);
  Path lid(List<Offset> points) => _turned(_way(points), hinge, -t * pi / 11);
  pen
    ..page(_shape(const [Offset(5.5, 9.6), Offset(18.5, 9.6), Offset(17.4, 21.5), Offset(6.6, 21.5)]))
    ..mark(const Offset(8.7, 15.2), Offset(_mid(15, 14.6, t), 15.2))
    ..line(lid(const [Offset(4, 7), Offset(20, 7)]), 2.2)
    ..line(lid(const [Offset(9.3, 6.2), Offset(9.3, 4.2), Offset(14.7, 4.2), Offset(14.7, 6.2)]));
}

/// A line of text with a cursor.
void _rename(Pen pen, double t) {
  final x = _mid(12, 17.5, t);
  pen
    ..page(_cut(2.5, 7, 21.5, 17, 3.5))
    ..mark(const Offset(5.5, 12), Offset(x - 3, 12), 3.2)
    ..trail(_way([Offset(x, 3.5), Offset(x, 20.5)]))
    ..trail(_way([Offset(x - 2.3, 3.5), Offset(x + 2.3, 3.5)]))
    ..trail(_way([Offset(x - 2.3, 20.5), Offset(x + 2.3, 20.5)]));
}

/// A short stroke in the colour of a state.
void _status(Pen pen, double t) =>
    pen.solid(_shape(const [Offset(2, 5), Offset(22, 5), Offset(17, 19), Offset(2, 19)]));

/// Two slips that change places, like two languages.
void _language(Pen pen, double t) {
  final way = _mid(0, 7, t);
  pen
    ..back(_cut(9.5 - way, 2.5, 21.5 - way, 14, 3.5))
    ..page(_cut(2.5 + way, 9.5, 14.5 + way, 21.5, 3.5))
    ..mark(Offset(5.2 + way, 14), Offset(11.6 + way, 14), 2.6)
    ..line(_way([Offset(5.2 + way, 18), Offset(9.6 + way, 18)]));
}

/// A page on which one line gets marked.
void _page(Pen pen, double t) {
  pen
    ..page(_cut(4, 2.5, 20, 21.5, 4.5))
    ..line(_way(const [Offset(7.5, 8), Offset(12.5, 8)]))
    ..mark(const Offset(7.5, 12.6), Offset(_mid(11.5, 16.5, t), 12.6), _mid(2.6, 4, t))
    ..line(_way([const Offset(7.5, 17.2), Offset(_mid(16.5, 13.5, t), 17.2)]));
}

/// Lines of text without a page. They move together, and the first one gets marked.
void _text(Pen pen, double t) {
  final step = _mid(5.6, 5, t);
  pen.mark(Offset(3.5, 12 - 1.5 * step), Offset(_mid(12.5, 20.5, t), 12 - 1.5 * step), _mid(2.6, 4, t));
  for (final (i, end) in const [20.5, 17.0, 13.0].indexed) {
    pen.line(_way([Offset(3.5, 12 + (i - .5) * step), Offset(end, 12 + (i - .5) * step)]), 2);
  }
}

/// A sheet between the corners of a camera. The line of the reader goes down over it.
void _scan(Pen pen, double t) {
  final y = _mid(8.5, 15.5, t), out = _mid(0, 1, t);
  pen
    ..page(_cut(6.5, 5, 17.5, 19, 3))
    ..mark(Offset(_mid(4, 2.5, t), y), Offset(_mid(20, 21.5, t), y), 2.8);
  for (final (x, y) in const [(-1, -1), (1, -1), (-1, 1), (1, 1)]) {
    final corner = Offset(12 + x * (9.5 - out), 12 + y * (9.5 - out));
    pen.line(_way([corner - Offset(x * 3.2, 0), corner, corner - Offset(0, y * 3.2)]), 2);
  }
}

/// A page whose lower part was torn off. It goes away to one side.
void _share(Pen pen, double t) {
  const edge = [Offset(19.5, 12), Offset(15.8, 13.8), Offset(12, 11.6), Offset(8.2, 13.8), Offset(4.5, 12)];
  final gone = Matrix4.identity()
    ..translateByDouble(_mid(0, 1.8, t), _mid(2.6, 2.9, t), 0, 1)
    ..rotateZ(_mid(0, .09, t));
  pen
    ..back(_shape(const [Offset(4.5, 2), Offset(15.5, 2), Offset(19.5, 6), ...edge]))
    ..line(_way(const [Offset(8, 7), Offset(12.5, 7)]))
    ..page(_shape([...edge, const Offset(4.5, 18.2), const Offset(19.5, 18.2)]).transform(gone.storage))
    ..mark(Offset(_mid(7.5, 9, t), _mid(18, 18.6, t)), Offset(_mid(14, 16, t), _mid(18, 19.2, t)), 2.6);
}
