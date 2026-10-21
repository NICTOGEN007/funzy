import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// The one thing the app remembers about the player: their name, so it
/// doesn't have to be typed again at every launch.
abstract class NameStore {
  /// The saved name, or null if there isn't one.
  Future<String?> load();
  Future<void> save(String name);
}

class MemoryNameStore implements NameStore {
  MemoryNameStore([this._name]);
  String? _name;

  @override
  Future<String?> load() async => _name;

  @override
  Future<void> save(String name) async => _name = name;
}

class FileNameStore implements NameStore {
  /// [file] is where the name is kept; by default a file in the app's own
  /// folder.
  FileNameStore({Future<File> Function()? file}) : _file = file ?? _defaultFile;

  final Future<File> Function() _file;

  static Future<File> _defaultFile() async =>
      File('${(await getApplicationSupportDirectory()).path}/player_name.txt');

  @override
  Future<String?> load() async {
    try {
      final name = (await (await _file()).readAsString()).trim();
      return name.isEmpty ? null : name;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> save(String name) async {
    try {
      await (await _file()).writeAsString(name.trim());
    } catch (_) {
      // Not being able to remember the name shouldn't get in the way of play.
    }
  }
}
