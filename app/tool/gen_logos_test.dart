// Draws the app logo concepts as PNGs in ../branding/logos/ (and a contact
// sheet to compare them). Run from app/ with:
//
//   flutter test tool/gen_logos_test.dart
//
// Each logo is a full-bleed 1024x1024 square (the operating system rounds it);
// the contact sheet shows them rounded the way a phone will.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funzy/ui/theme.dart';

const _size = 1024.0;
const _out = '../branding/logos';
const _shadow = FunzyColors.shadow;

/// Which part of a logo is being drawn: everything, or just the background
/// tile or the artwork on top (an adaptive Android icon wants them apart).
String _layer = 'all';

Color _mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;

/// A lump of clay in the shape of [path], lit from the top left.
void clay(
  Canvas canvas,
  Path path,
  Color color, {
  double depth = 22,
  bool drop = true,
}) {
  if (_layer == 'bg') return;
  final b = path.getBounds();
  if (drop) {
    canvas.drawPath(
      path.shift(Offset(depth * 0.5, depth * 0.95)),
      Paint()
        ..color = _shadow.withValues(alpha: 0.38)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, depth * 0.9),
    );
    canvas.drawPath(
      path.shift(Offset(-depth * 0.5, -depth * 0.6)),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.55)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, depth * 0.7),
    );
  }
  canvas.drawPath(
    path,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [_mix(color, Colors.white, 0.16), _mix(color, _shadow, 0.1)],
      ).createShader(b),
  );
  canvas.save();
  canvas.clipPath(path);
  final big = Path()..addRect(b.inflate(depth * 8));
  Path outside(Offset by) =>
      Path.combine(PathOperation.difference, big, path.shift(by));
  canvas.drawPath(
    outside(Offset(depth * 0.55, depth * 0.55)),
    Paint()
      ..color = Colors.white.withValues(alpha: 0.8)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, depth * 0.5),
  );
  canvas.drawPath(
    outside(Offset(-depth * 0.7, -depth * 0.7)),
    Paint()
      ..color = _shadow.withValues(alpha: 0.24)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, depth * 0.65),
  );
  canvas.restore();
}

/// A dent pressed into the surface (pips, d-pad, eyes).
void dent(Canvas canvas, Path path, Color color, {double depth = 12}) {
  if (_layer == 'bg') return;
  final b = path.getBounds();
  canvas.drawPath(path, Paint()..color = color);
  canvas.save();
  canvas.clipPath(path);
  final big = Path()..addRect(b.inflate(depth * 8));
  Path outside(Offset by) =>
      Path.combine(PathOperation.difference, big, path.shift(by));
  canvas.drawPath(
    outside(Offset(depth * 0.5, depth * 0.5)),
    Paint()
      ..color = Colors.black.withValues(alpha: 0.35)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, depth * 0.5),
  );
  canvas.drawPath(
    outside(Offset(-depth * 0.5, -depth * 0.5)),
    Paint()
      ..color = Colors.white.withValues(alpha: 0.18)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, depth * 0.5),
  );
  canvas.restore();
}

Path rrect(double l, double t, double w, double h, double r) => Path()
  ..addRRect(
    RRect.fromRectAndRadius(Rect.fromLTWH(l, t, w, h), Radius.circular(r)),
  );

Path circle(double x, double y, double r) =>
    Path()..addOval(Rect.fromCircle(center: Offset(x, y), radius: r));

Path union(List<Path> paths) =>
    paths.reduce((a, b) => Path.combine(PathOperation.union, a, b));

Path rotated(Path p, double degrees, Offset around) {
  final m = Matrix4.identity()
    ..translateByDouble(around.dx, around.dy, 0, 1)
    ..rotateZ(degrees * math.pi / 180)
    ..translateByDouble(-around.dx, -around.dy, 0, 1);
  return p.transform(m.storage);
}

/// A polygon with softly rounded corners.
Path softPolygon(List<Offset> pts, double round) {
  final path = Path();
  for (var i = 0; i < pts.length; i++) {
    final prev = pts[(i + pts.length - 1) % pts.length];
    final cur = pts[i];
    final next = pts[(i + 1) % pts.length];
    Offset toward(Offset from, Offset to) {
      final d = to - from;
      return from + d / d.distance * round;
    }

    final a = toward(cur, prev), b = toward(cur, next);
    if (i == 0) {
      path.moveTo(a.dx, a.dy);
    } else {
      path.lineTo(a.dx, a.dy);
    }
    path.quadraticBezierTo(cur.dx, cur.dy, b.dx, b.dy);
  }
  return path..close();
}

/// The background tile: a soft gradient with the clay shading inside.
void tile(Canvas canvas, Color top, Color bottom) {
  if (_layer == 'fg') return;
  final rect = const Rect.fromLTWH(0, 0, _size, _size);
  canvas.drawRect(
    rect,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [top, bottom],
      ).createShader(rect),
  );
  // A soft glow top left, a soft shade bottom right.
  canvas.drawRect(
    rect,
    Paint()
      ..shader = ui.Gradient.radial(const Offset(260, 220), 760, [
        Colors.white.withValues(alpha: 0.32),
        Colors.white.withValues(alpha: 0),
      ]),
  );
}

// ---- the concepts ----------------------------------------------------------

/// A: a big puffy F on lilac, with candy balls.
void logoF(Canvas c) {
  tile(c, const Color(0xFFB9A3FF), const Color(0xFF7D5CE6));
  final f = union([
    rrect(330, 230, 170, 580, 70),
    rrect(330, 230, 420, 170, 70),
    rrect(330, 470, 320, 150, 70),
  ]);
  clay(c, f, FunzyColors.surface, depth: 30);
  clay(c, circle(790, 600, 62), FunzyColors.markX, depth: 18);
  clay(c, circle(690, 760, 46), FunzyColors.gold, depth: 14);
  clay(c, circle(235, 760, 36), FunzyColors.markO, depth: 12);
}

/// B: a game controller on mint.
void logoController(Canvas c) {
  tile(c, const Color(0xFF9DF2CB), const Color(0xFF3FC795));
  final body = union([
    rrect(150, 340, 724, 300, 150),
    circle(300, 620, 150),
    circle(724, 620, 150),
  ]);
  clay(
    c,
    rotated(body, -6, const Offset(512, 512)),
    FunzyColors.surface,
    depth: 28,
  );
  c.save();
  c.translate(0, 0);
  c.rotate(-6 * math.pi / 180);
  c.translate(-52, 36); // keep the details on the rotated body
  final pad = union([
    rrect(268, 438, 150, 52, 22),
    rrect(317, 389, 52, 150, 22),
  ]);
  dent(c, pad, FunzyColors.ink.withValues(alpha: 0.85), depth: 10);
  clay(c, circle(680, 470, 46), FunzyColors.markX, depth: 12);
  clay(c, circle(770, 410, 46), FunzyColors.gold, depth: 12);
  clay(c, circle(770, 520, 46), FunzyColors.markO, depth: 12);
  c.restore();
}

/// C: a tilted die with a ball and a triangle on pink.
void logoDice(Canvas c) {
  tile(c, const Color(0xFFFFA8C9), const Color(0xFFF0629C));
  final die = rotated(
    rrect(300, 290, 440, 440, 110),
    -12,
    const Offset(520, 510),
  );
  clay(c, die, FunzyColors.surface, depth: 30);
  c.save();
  c.translate(520, 510);
  c.rotate(-12 * math.pi / 180);
  c.translate(-520, -510);
  for (final (x, y) in const [
    (410.0, 400.0),
    (630.0, 400.0),
    (520.0, 510.0),
    (410.0, 620.0),
    (630.0, 620.0),
  ]) {
    dent(c, circle(x, y, 38), FunzyColors.ink, depth: 10);
  }
  c.restore();
  clay(c, circle(240, 300, 98), FunzyColors.markO, depth: 22);
  clay(
    c,
    softPolygon(const [
      Offset(790, 640),
      Offset(930, 880),
      Offset(650, 880),
    ], 36),
    FunzyColors.gold,
    depth: 20,
  );
}

/// D: a round clay buddy with button ears.
void logoBuddy(Canvas c) {
  tile(c, const Color(0xFFFFE08A), const Color(0xFFFFB02E));
  clay(c, circle(270, 330, 112), FunzyColors.mint, depth: 20);
  clay(c, circle(754, 330, 112), FunzyColors.markX, depth: 20);
  clay(c, circle(512, 570, 330), FunzyColors.primary, depth: 34);
  for (final x in const [390.0, 634.0]) {
    clay(c, circle(x, 520, 84), Colors.white, depth: 14);
    dent(c, circle(x + 8, 530, 36), FunzyColors.ink, depth: 8);
  }
  final smile = Path()
    ..moveTo(372, 650)
    ..quadraticBezierTo(512, 790, 652, 650);
  if (_layer == 'bg') return;
  c.drawPath(
    smile.shift(const Offset(5, 8)),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 44
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(alpha: 0.45)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
  );
  c.drawPath(
    smile,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 42
      ..strokeCap = StrokeCap.round
      ..color = FunzyColors.ink,
  );
  clay(
    c,
    circle(300, 640, 44),
    FunzyColors.markX.withValues(alpha: 0.9),
    depth: 8,
    drop: false,
  );
  clay(
    c,
    circle(724, 640, 44),
    FunzyColors.markX.withValues(alpha: 0.9),
    depth: 8,
    drop: false,
  );
}

/// E: the three game pieces on deep indigo.
void logoPieces(Canvas c) {
  tile(c, const Color(0xFF5B49B8), const Color(0xFF2A2060));
  clay(
    c,
    softPolygon(const [
      Offset(512, 170),
      Offset(740, 520),
      Offset(284, 520),
    ], 46),
    FunzyColors.gold,
    depth: 28,
  );
  clay(c, circle(340, 700, 190), FunzyColors.markX, depth: 30);
  clay(
    c,
    rotated(rrect(520, 520, 330, 330, 84), 10, const Offset(685, 685)),
    FunzyColors.markO,
    depth: 30,
  );
}

final _concepts = <(String, String, void Function(Canvas))>[
  ('a', 'Puffy F', logoF),
  ('b', 'Controller', logoController),
  ('c', 'Dice', logoDice),
  ('d', 'Buddy', logoBuddy),
  ('e', 'Pieces', logoPieces),
];

Future<ui.Image> _render(
  void Function(Canvas) draw, {
  double size = _size,
}) async {
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec, Rect.fromLTWH(0, 0, size, size));
  canvas.scale(size / _size);
  draw(canvas);
  return rec.endRecording().toImage(size.round(), size.round());
}

Future<void> _save(ui.Image image, String name) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  await Directory(_out).create(recursive: true);
  await File('$_out/$name.png').writeAsBytes(data!.buffer.asUint8List());
}

// ---- app icons -------------------------------------------------------------

const _icons = '../branding/icons';

/// One layer of a concept, drawn at 1024.
Future<ui.Image> _layerOf(void Function(Canvas) draw, String layer) async {
  _layer = layer;
  try {
    return await _render(draw);
  } finally {
    _layer = 'all';
  }
}

/// [src] (1024 square) at [size], optionally with a margin ([inset] is the
/// fraction of the width left empty in total) and rounded corners.
Future<ui.Image> _scaled(
  ui.Image src,
  int size, {
  double inset = 0,
  bool rounded = false,
}) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec, Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()));
  final dst = Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble());
  if (rounded) {
    c.clipRRect(RRect.fromRectAndRadius(dst, Radius.circular(size * 0.225)));
  }
  c.drawImageRect(
    src,
    const Rect.fromLTWH(0, 0, _size, _size),
    dst.deflate(size * inset / 2),
    Paint()..filterQuality = FilterQuality.high,
  );
  return rec.endRecording().toImage(size, size);
}

Future<void> _write(ui.Image image, String path) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  final file = File(path);
  await file.parent.create(recursive: true);
  await file.writeAsBytes(data!.buffer.asUint8List());
}

/// Android launcher icons (legacy and adaptive), a Linux icon and a 1024
/// master, for one concept, under ../branding/icons/ (one folder per concept).
Future<ui.Image> _exportIcons(String id, void Function(Canvas) draw) async {
  final all = await _layerOf(draw, 'all');
  final background = await _layerOf(draw, 'bg');
  final foreground = await _layerOf(draw, 'fg');
  final out = '$_icons/$id';
  const densities = {
    'mdpi': (48, 108),
    'hdpi': (72, 162),
    'xhdpi': (96, 216),
    'xxhdpi': (144, 324),
    'xxxhdpi': (192, 432),
  };
  for (final e in densities.entries) {
    final (legacy, layer) = e.value;
    final dir = '$out/android/mipmap-${e.key}';
    await _write(
      await _scaled(all, legacy, rounded: true),
      '$dir/ic_launcher.png',
    );
    await _write(
      await _scaled(background, layer),
      '$dir/ic_launcher_background.png',
    );
    // The visible part of an adaptive icon is the middle two thirds.
    await _write(
      await _scaled(foreground, layer, inset: 0.24),
      '$dir/ic_launcher_foreground.png',
    );
  }
  final xml = File('$out/android/mipmap-anydpi-v26/ic_launcher.xml');
  await xml.parent.create(recursive: true);
  await xml.writeAsString('''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@mipmap/ic_launcher_background"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
</adaptive-icon>
''');
  await _write(await _scaled(all, 512, rounded: true), '$out/linux/funzy.png');
  await _write(all, '$out/icon-1024.png');

  // How a phone will cut it: a circle and a squircle.
  final rec = ui.PictureRecorder();
  const cell = 330.0;
  final c = Canvas(rec, const Rect.fromLTWH(0, 0, cell * 2 + 30, cell));
  final bg = await _scaled(background, 330);
  final fg = await _scaled(foreground, 330, inset: 0.24);
  for (var i = 0; i < 2; i++) {
    final r = Rect.fromLTWH(i * (cell + 30), 0, cell, cell);
    c.save();
    c.clipPath(
      i == 0
          ? (Path()..addOval(r))
          : (Path()..addRRect(
              RRect.fromRectAndRadius(r, const Radius.circular(cell * 0.3)),
            )),
    );
    c.drawImage(bg, r.topLeft, Paint());
    c.drawImage(fg, r.topLeft, Paint());
    c.restore();
  }
  return rec.endRecording().toImage((cell * 2 + 30).round(), cell.round());
}

void main() {
  setUpAll(() async {
    Future<void> load(String family, String path) async {
      final bytes = await File(path).readAsBytes();
      final loader = FontLoader(
        family,
      )..addFont(Future.value(ByteData.view(Uint8List.fromList(bytes).buffer)));
      await loader.load();
    }

    await load('LilitaOne', 'assets/fonts/LilitaOne-Regular.ttf');
  });

  testWidgets('draw every logo concept and a contact sheet', (tester) async {
    await tester.runAsync(() async {
      final images = <String, ui.Image>{};
      for (final (id, _, draw) in _concepts) {
        final image = await _render(draw);
        images[id] = image;
        await _save(image, 'logo-$id');
      }

      // The contact sheet: each logo rounded like a phone shows it.
      const cell = 440.0, gap = 70.0, cols = 3;
      const rows = 2;
      const w = cols * cell + (cols + 1) * gap;
      const h = rows * (cell + 90) + (rows + 1) * gap - 40;
      final rec = ui.PictureRecorder();
      final c = Canvas(rec, const Rect.fromLTWH(0, 0, w, h));
      c.drawRect(
        const Rect.fromLTWH(0, 0, w, h),
        Paint()..color = FunzyColors.bg,
      );
      for (final (i, (id, name, _)) in _concepts.indexed) {
        final x = gap + (i % cols) * (cell + gap);
        final y = gap + (i ~/ cols) * (cell + 90 + gap) - 20;
        final rr = RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, cell, cell),
          const Radius.circular(cell * 0.225),
        );
        c.drawRRect(
          rr.shift(const Offset(8, 16)),
          Paint()
            ..color = _shadow.withValues(alpha: 0.3)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
        );
        c.save();
        c.clipRRect(rr);
        c.drawImageRect(
          images[id]!,
          const Rect.fromLTWH(0, 0, _size, _size),
          Rect.fromLTWH(x, y, cell, cell),
          Paint()..filterQuality = FilterQuality.high,
        );
        c.restore();
        final label = TextPainter(
          text: TextSpan(
            text: '${id.toUpperCase()}  $name',
            style: const TextStyle(
              fontFamily: 'LilitaOne',
              fontSize: 40,
              color: FunzyColors.ink,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        label.paint(c, Offset(x + (cell - label.width) / 2, y + cell + 22));
      }
      final sheet = await rec.endRecording().toImage(w.round(), h.round());
      await _save(sheet, 'contact-sheet');
    });
  });

  testWidgets('export the app icons for A and D', (tester) async {
    await tester.runAsync(() async {
      final previews = <ui.Image>[];
      for (final (id, _, draw) in _concepts) {
        if (id != 'a' && id != 'd') continue;
        previews.add(await _exportIcons(id, draw));
      }
      final rec = ui.PictureRecorder();
      final c = Canvas(rec, const Rect.fromLTWH(0, 0, 720, 740));
      c.drawRect(
        const Rect.fromLTWH(0, 0, 720, 740),
        Paint()..color = FunzyColors.bg,
      );
      for (final (i, p) in previews.indexed) {
        c.drawImage(p, Offset(30, 30 + i * 360.0), Paint());
      }
      final sheet = await rec.endRecording().toImage(720, 740);
      await _write(sheet, '$_icons/preview.png');
    });
  });
}
