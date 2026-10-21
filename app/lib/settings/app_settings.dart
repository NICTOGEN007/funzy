import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:funzy_core/funzy_core.dart' show Difficulty;
import 'package:path_provider/path_provider.dart';

import '../audio/sfx.dart';
import '../ui/haptics.dart';

/// Where the settings are kept between launches.
abstract class SettingsStore {
  Future<Map<String, dynamic>> load();
  Future<void> save(Map<String, dynamic> data);
}

class MemorySettingsStore implements SettingsStore {
  MemorySettingsStore([Map<String, dynamic>? initial]) : _data = {...?initial};
  Map<String, dynamic> _data;

  @override
  Future<Map<String, dynamic>> load() async => {..._data};

  @override
  Future<void> save(Map<String, dynamic> data) async => _data = {...data};
}

class FileSettingsStore implements SettingsStore {
  FileSettingsStore({Future<File> Function()? file})
    : _file = file ?? _defaultFile;

  final Future<File> Function() _file;

  static Future<File> _defaultFile() async =>
      File('${(await getApplicationSupportDirectory()).path}/settings.json');

  @override
  Future<Map<String, dynamic>> load() async {
    try {
      final json = jsonDecode(await (await _file()).readAsString());
      return json is Map<String, dynamic> ? json : {};
    } catch (_) {
      return {};
    }
  }

  @override
  Future<void> save(Map<String, dynamic> data) async {
    try {
      await (await _file()).writeAsString(jsonEncode(data));
    } catch (_) {
      // Failing to remember a setting shouldn't get in the way of play.
    }
  }
}

/// What the player has chosen in Settings. Changing anything applies it at
/// once (the sound engine, the vibration switch) and saves it.
class AppSettings extends ChangeNotifier {
  AppSettings({SettingsStore? store}) : _store = store ?? FileSettingsStore() {
    // The speaker button in a game flips the same switch.
    SfxService.instance.muted.addListener(_mutedElsewhere);
  }

  /// The one the app uses; tests build their own with a memory store.
  static final instance = AppSettings();

  static const defaultControlOpacity = 0.62;

  final SettingsStore _store;
  Future<void> _saving = Future.value();

  /// Sound effects loudness, 0..1.
  double get volume => _volume;
  double _volume = 1;

  bool get soundOn => _soundOn;
  bool _soundOn = true;

  /// Buzzes on taps, hits and goals.
  bool get vibration => _vibration;
  bool _vibration = true;

  /// How hard the bots are when Play vs AI opens.
  Difficulty get difficulty => _difficulty;
  Difficulty _difficulty = Difficulty.medium;

  /// How solid the Fighters on-screen buttons are, 0.3..1.
  double get controlOpacity => _controlOpacity;
  double _controlOpacity = defaultControlOpacity;

  Future<void> load() async {
    final data = await _store.load();
    final v = data['volume'];
    if (v is num) _volume = v.toDouble().clamp(0.0, 1.0);
    if (data['sound'] is bool) _soundOn = data['sound'] as bool;
    if (data['vibration'] is bool) _vibration = data['vibration'] as bool;
    _difficulty = Difficulty.values.firstWhere(
      (d) => d.name == data['difficulty'],
      orElse: () => Difficulty.medium,
    );
    final o = data['controlOpacity'];
    if (o is num) _controlOpacity = o.toDouble().clamp(0.3, 1.0);
    _apply();
    notifyListeners();
  }

  void setVolume(double value) {
    _volume = value.clamp(0.0, 1.0);
    _changed();
  }

  void setSoundOn(bool on) {
    _soundOn = on;
    _changed();
  }

  void setVibration(bool on) {
    _vibration = on;
    _changed();
  }

  void setDifficulty(Difficulty value) {
    _difficulty = value;
    _changed();
  }

  void setControlOpacity(double value) {
    _controlOpacity = value.clamp(0.3, 1.0);
    _changed();
  }

  void resetToDefaults() {
    _volume = 1;
    _soundOn = true;
    _vibration = true;
    _difficulty = Difficulty.medium;
    _controlOpacity = defaultControlOpacity;
    _changed();
  }

  @override
  void dispose() {
    SfxService.instance.muted.removeListener(_mutedElsewhere);
    super.dispose();
  }

  void _mutedElsewhere() {
    final on = !SfxService.instance.muted.value;
    if (on == _soundOn) return;
    _soundOn = on;
    _changed();
  }

  void _apply() {
    final sfx = SfxService.instance;
    sfx.masterVolume.value = _volume;
    if (sfx.muted.value == _soundOn) sfx.muted.value = !_soundOn;
    Haptics.enabled = _vibration;
  }

  void _changed() {
    _apply();
    notifyListeners();
    final data = {
      'volume': _volume,
      'sound': _soundOn,
      'vibration': _vibration,
      'difficulty': _difficulty.name,
      'controlOpacity': _controlOpacity,
    };
    // One write at a time, in order, so the last change is what is kept.
    _saving = _saving.then((_) => _store.save(data));
  }

  /// For tests: wait until everything changed so far has been written.
  @visibleForTesting
  Future<void> get saved => _saving;
}
