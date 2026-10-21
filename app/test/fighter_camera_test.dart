import 'package:flutter_test/flutter_test.dart';
import 'package:funzy/games/fighter/camera.dart';
import 'package:funzy_games/funzy_games.dart';

({double x, double y}) at(double x, [double y = 0]) => (x: x, y: y);

void main() {
  const phone = 836 / 386; // a phone held sideways

  test('fighters far apart show the whole arena', () {
    final (c, w, lift) = FighterCamera.frame([at(0.2), at(2.2)], phone);
    expect(w, FighterStage.width);
    expect(c, FighterStage.width / 2);
    expect(lift, 0);
  });

  test('fighters close together zoom in and the picture follows them', () {
    final (c, w, _) = FighterCamera.frame([at(0.3), at(0.6)], phone);
    expect(w, lessThan(FighterStage.width));
    expect(c, closeTo(w / 2, 1e-9), reason: 'held against the left wall');
    final (c2, w2, _) = FighterCamera.frame([at(1.8), at(2.1)], phone);
    expect(c2 + w2 / 2, closeTo(FighterStage.width, 1e-9));
  });

  test('the picture never shows past a wall', () {
    for (final xs in [
      [0.11, 0.4],
      [2.0, 2.29],
      [1.0, 1.3],
    ]) {
      final (c, w, _) = FighterCamera.frame([at(xs[0]), at(xs[1])], phone);
      expect(c - w / 2, greaterThanOrEqualTo(-1e-9));
      expect(c + w / 2, lessThanOrEqualTo(FighterStage.width + 1e-9));
    }
  });

  test('never zooms so far that a fighter fills the screen', () {
    final (_, w, _) = FighterCamera.frame([at(1.2), at(1.3)], phone);
    expect(
      w / phone,
      greaterThanOrEqualTo(FighterCamera.minVisibleHeight - 1e-9),
    );
  });

  test('a jump lifts the camera so the head stays in view', () {
    final grounded = FighterCamera.frame([at(1.0), at(1.4)], phone);
    final jumping = FighterCamera.frame([at(1.0, 0.47), at(1.4)], phone);
    expect(jumping.$3, greaterThan(grounded.$3));
    // The head of the jumper sits below the top margin.
    final visibleH = jumping.$2 / phone;
    final headScreenY =
        FighterCamera.groundFraction * visibleH +
        jumping.$3 -
        (0.47 + FighterCamera.fighterHeight);
    expect(
      headScreenY,
      greaterThanOrEqualTo(FighterCamera.topMargin * visibleH - 1e-9),
    );
  });

  test('the fighters are much bigger on a phone than the old fixed view', () {
    // Old: stage 476 wide showing the whole 2.4 arena -> 198 px per unit.
    // New: the full 836 px width over the visible width.
    final (_, w, _) = FighterCamera.frame([at(0.9), at(1.5)], phone);
    expect(836 / w, greaterThan(198 * 1.5));
  });

  test('update eases toward the target and snap jumps straight there', () {
    final cam = FighterCamera();
    cam.update([at(1.0), at(1.3)], phone, 0.016, snap: true);
    final snapped = cam.visW;
    expect(snapped, lessThan(FighterStage.width));
    cam.update([at(0.2), at(2.2)], phone, 0.016);
    expect(cam.visW, greaterThan(snapped));
    expect(cam.visW, lessThan(FighterStage.width), reason: 'still easing');
    for (var i = 0; i < 300; i++) {
      cam.update([at(0.2), at(2.2)], phone, 0.016);
    }
    expect(cam.visW, closeTo(FighterStage.width, 0.01));
  });

  test('a big moment pushes the camera in toward it, inside the walls', () {
    final cam = FighterCamera();
    cam.update([at(1.0), at(1.6)], phone, 0.016, snap: true);
    final calm = cam.visW;
    cam.update(
      [at(1.0), at(1.6)],
      phone,
      0.016,
      snap: true,
      punch: 1,
      focus: 1.6,
    );
    expect(cam.visW, lessThan(calm));
    expect(cam.visW, greaterThan(calm * (1 - FighterCamera.maxPunch) - 1e-9));
    expect(cam.left, greaterThanOrEqualTo(-1e-9));
    expect(cam.left + cam.visW, lessThanOrEqualTo(FighterStage.width + 1e-9));
    // And it eases back out when the moment is over.
    for (var i = 0; i < 300; i++) {
      cam.update([at(1.0), at(1.6)], phone, 0.016);
    }
    expect(cam.visW, closeTo(calm, 0.02));
  });
}
