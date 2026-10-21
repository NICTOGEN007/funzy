import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:funzy_core/funzy_core.dart';

import '../audio/sfx.dart';
import '../games/registry.dart';
import '../net/lan_discovery.dart';

/// Unambiguous letters and digits (no 0/O or 1/I).
const _codeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

String generateRoomCode([Random? random]) {
  final r = random ?? Random.secure();
  return String.fromCharCodes([
    for (var i = 0; i < 6; i++)
      _codeAlphabet.codeUnitAt(r.nextInt(_codeAlphabet.length)),
  ]);
}

/// Owns everything for one room on this device and exposes it to the UI.
/// For a hosting device that includes the [RoomHost] itself.
class RoomController extends ChangeNotifier {
  RoomController(this.client, {this.host, this.lan, this.advertiser}) {
    _sub = client.changes.listen((_) {
      _countResult();
      _playLobbySounds();
      notifyListeners();
    });
  }

  final RoomClient client;
  final RoomHost? host;
  final LanHostTransport? lan;
  final LanAdvertiser? advertiser;
  late final StreamSubscription<void> _sub;
  bool _disposed = false;
  GameSession? _scored;

  /// Wins per player id, kept across rematches for as long as the room lives.
  final Map<String, int> scores = {};

  bool get isHost => host != null;

  int _playerCount = 0;
  GameSession? _startedSession;

  /// A chime when someone joins and a fanfare when a game (or a rematch)
  /// begins. Skipped for the first state we see, so opening the room is quiet.
  void _playLobbySounds() {
    final count = client.players.length;
    if (_playerCount > 0 && count > _playerCount) {
      SfxService.instance.play(Sfx.join);
    }
    _playerCount = count;

    final session = client.session;
    if (session != null && !identical(session, _startedSession)) {
      SfxService.instance.play(Sfx.start);
    }
    _startedSession = session;
  }

  void _countResult() {
    final session = client.session;
    final result = session?.result;
    if (session == null || result == null || identical(session, _scored)) {
      return;
    }
    _scored = session;
    for (final id in result.winners) {
      scores[id] = (scores[id] ?? 0) + 1;
    }
  }

  static Future<RoomController> hosting({required String name}) async {
    final code = generateRoomCode();
    final host = RoomHost(
      code: code,
      games: [for (final g in games) g.definition],
    );
    final lan = LanHostTransport(port: lanPreferredPort);
    await lan.start();
    host.addTransport(lan);

    final client = host.createLocalClient(name);
    await client.connect();

    // Discovery is best-effort: the room still works by direct connection.
    LanAdvertiser? advertiser;
    try {
      advertiser = await LanAdvertiser.start(
        code: code,
        hostName: name,
        port: lan.port,
      );
    } catch (e) {
      debugPrint('LAN advertise failed: $e');
    }
    return RoomController(client, host: host, lan: lan, advertiser: advertiser);
  }

  static Future<RoomController> join({
    required String name,
    required DiscoveredRoom room,
  }) async {
    Object? lastError;
    for (final uri in room.uris) {
      final client = RoomClient(
        LanClientTransport(uri),
        name: name,
        // Ride out Wi-Fi blips: rejoin the same seat instead of leaving.
        reconnect: () => LanClientTransport(uri),
      );
      try {
        await client.connect();
        return RoomController(client);
      } catch (e) {
        lastError = e;
        await client.leave();
      }
    }
    throw lastError ?? StateError('room has no address');
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _sub.cancel();
    () async {
      await advertiser?.stop();
      await client.leave();
      await host?.close();
    }();
    super.dispose();
  }
}
