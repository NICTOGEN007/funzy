import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_soloud/flutter_soloud.dart';

/// Sound effects, named after the files in `assets/sfx/` (see
/// `tools/gen_sfx.py`, which synthesises them).
enum Sfx {
  roll,
  land,
  step,
  ladder,
  snake,
  win,
  turn,
  blocked,
  puckHit,
  puckWall,
  goal,
  beep,
  go,
  hitLight,
  hitHeavy,
  blockHit,
  whoosh,
  fireball,
  ko,
  eat,
  crash,
  tap,
  select,
  back,
  ready,
  join,
  start,
  hockeyHit,
  hockeyWall,
  hockeyPost,
  hockeyBump,
  hockeyGoal,
  cheer,
  dash,
  grab,
  parry,
  jump,
}

/// Plays short sound effects. Audio is best-effort: if the platform engine
/// can't start (no output device, unsupported platform), the game stays
/// silent instead of failing.
class SfxService {
  SfxService._();

  static final SfxService instance = SfxService._();

  /// Player-controlled mute (speaker button in the game screen).
  final ValueNotifier<bool> muted = ValueNotifier(false);

  /// How loud everything is, 0..1 (the Settings slider).
  final ValueNotifier<double> masterVolume = ValueNotifier(1);

  /// Tests switch this off so no native audio engine is touched.
  bool enabled = true;

  final _sources = <Sfx, AudioSource>{};
  Future<void>? _loading;

  Future<void> _load() async {
    try {
      final soloud = SoLoud.instance;
      await soloud.init();
      for (final sfx in Sfx.values) {
        _sources[sfx] = await soloud.loadAsset('assets/sfx/${sfx.name}.wav');
      }
    } catch (e) {
      debugPrint('Sound effects unavailable: $e');
    }
  }

  /// Starts the audio engine early so the first sound isn't delayed.
  Future<void> warmUp() {
    if (!enabled) return Future.value();
    return _loading ??= _load();
  }

  /// Fire and forget. [speed] shifts pitch (1.0 = as recorded).
  void play(Sfx sfx, {double volume = 1, double speed = 1}) {
    if (!enabled || muted.value) return;
    unawaited(_play(sfx, volume, speed));
  }

  Future<void> _play(Sfx sfx, double volume, double speed) async {
    await warmUp();
    final source = _sources[sfx];
    if (source == null) return;
    try {
      final handle = SoLoud.instance.play(
        source,
        volume: volume * masterVolume.value,
      );
      if (speed != 1) SoLoud.instance.setRelativePlaySpeed(handle, speed);
    } catch (e) {
      debugPrint('Could not play $sfx: $e');
    }
  }
}
