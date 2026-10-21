import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funzy/games/snakebattle/painter.dart';

void main() {
  Future<Uint8List> render(WidgetTester tester, List<Offset> points) async {
    final scene = SnakeScene()
      ..snakes = [
        SnakeShape(
          points: points,
          color: Colors.pink,
          heading: const Offset(1, 0),
          mine: true,
        ),
      ];
    const size = Size(200, 280);
    final rec = ui.PictureRecorder();
    SnakePainter(scene).paint(Canvas(rec), size);
    late Uint8List bytes;
    await tester.runAsync(() async {
      final image = await rec.endRecording().toImage(200, 280);
      bytes = (await image.toByteData())!.buffer.asUint8List();
      image.dispose();
    });
    return bytes;
  }

  testWidgets('straight runs are drawn the same as their two end points', (
    tester,
  ) async {
    // Down 8 cells, then right 6: a point per cell versus just the corners.
    final cells = [
      for (var y = 2; y <= 10; y++) Offset(3.5, y + 0.5),
      for (var x = 4; x <= 9; x++) Offset(x + 0.5, 10.5),
    ];
    final corners = [cells.first, const Offset(3.5, 10.5), cells.last];
    final a = await render(tester, cells);
    final b = await render(tester, corners);
    expect(a, b);
    expect(a.any((byte) => byte != 0), isTrue, reason: 'something was drawn');
  });

  testWidgets('a bend in the middle is kept', (tester) async {
    final bent = [
      const Offset(2.5, 2.5),
      const Offset(3.5, 2.5),
      const Offset(3.5, 3.5),
      const Offset(3.5, 4.5),
    ];
    final straight = [bent.first, bent.last];
    expect(await render(tester, bent), isNot(await render(tester, straight)));
  });

  test('the floor is a still layer: it never asks to repaint', () {
    expect(
      const SnakeBoardPainter().shouldRepaint(const SnakeBoardPainter()),
      isFalse,
    );
  });
}
