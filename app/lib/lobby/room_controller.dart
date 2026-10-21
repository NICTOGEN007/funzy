import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart' show createBot;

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
  RoomController(
    this.client, {
    this.host,
    this.lan,
    this.advertiser,
    this.relay,
  }) {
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

  /// Set for a room hosted online: the connection to the relay server.
  final RelayHostTransport? relay;

  /// The host's link to the relay dropped, so guests can no longer reach
  /// this room.
  bool get relayLost => _relayLost;
  bool _relayLost = false;
  late final StreamSubscription<void> _sub;
  bool _disposed = false;
  GameSession? _scored;

  /// Set for a solo room: bots join over this link and play through it.
  LoopbackHostTransport? _botLink;
  final List<BotPlayer> _bots = [];

  /// A room only this device is in, played against bots.
  bool get isSolo => _botLink != null;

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

  /// A room for playing against bots. It touches no network (no LAN
  /// broadcast, no sockets), so it works with no connection at all. Call
  /// [startVsBots] to seat the bots and begin.
  static Future<RoomController> solo({required String name}) async {
    final host = RoomHost(
      code: 'SOLO',
      games: [for (final g in games) g.definition],
    );
    final link = LoopbackHostTransport();
    host.addTransport(link);
    final client = host.createLocalClient(name);
    await client.connect();
    final controller = RoomController(client, host: host);
    controller._botLink = link;
    return controller;
  }

  /// Seats [count] fresh bots of [difficulty] for the game the host picked,
  /// and starts it. Bots from an earlier match are sent home first.
  Future<void> startVsBots({
    required String gameId,
    required Difficulty difficulty,
    required int count,
  }) async {
    final link = _botLink;
    if (link == null) throw StateError('not a solo room');
    await _dismissBots();
    for (var i = 0; i < count; i++) {
      final brain = createBot(gameId, difficulty);
      if (brain == null) throw StateError('no bot for $gameId');
      _bots.add(
        await BotPlayer.join(link, name: botName(difficulty, i), brain: brain),
      );
    }
    await _until(
      () =>
          client.players.length == count + 1 &&
          client.players.every((p) => p.isHost || p.ready),
    );
    client.pickGame(gameId);
    client.startGame();
  }

  Future<void> _dismissBots() async {
    for (final bot in _bots) {
      await bot.leave();
    }
    _bots.clear();
    await _until(() => client.players.length == 1);
  }

  Future<void> _until(bool Function() ready) async {
    final end = DateTime.now().add(const Duration(seconds: 5));
    while (!ready()) {
      if (DateTime.now().isAfter(end)) throw StateError('room did not settle');
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  /// A private room reachable from anywhere through the relay. It isn't
  /// opened on the local network. A code the relay already has is retried
  /// with a fresh one.
  static Future<RoomController> hostingOnline({
    required String name,
    required Uri server,
  }) async {
    RelayHostTransport? relay;
    late String code;
    for (var attempt = 0; relay == null; attempt++) {
      code = generateRoomCode();
      final candidate = RelayHostTransport(server, code);
      try {
        await candidate.start();
        relay = candidate;
      } on RelayException catch (e) {
        if (!e.conflict || attempt >= 4) rethrow;
      }
    }
    final host = RoomHost(
      code: code,
      games: [for (final g in games) g.definition],
    );
    host.addTransport(relay);
    final client = host.createLocalClient(name);
    await client.connect();
    final controller = RoomController(client, host: host, relay: relay);
    relay.lost.then((_) {
      if (controller._disposed) return;
      controller._relayLost = true;
      controller.notifyListeners();
    });
    return controller;
  }

  static Future<RoomController> joinOnline({
    required String name,
    required Uri server,
    required String code,
  }) async {
    final client = RoomClient(
      RelayClientTransport(server, code),
      name: name,
      // Ride out network blips: rejoin the same seat instead of leaving.
      reconnect: () => RelayClientTransport(server, code),
    );
    try {
      await client.connect();
      return RoomController(client);
    } catch (e) {
      await client.leave();
      rethrow;
    }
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
    // Stop the bots thinking at once; they leave the room below.
    for (final bot in _bots) {
      bot.driver.stop();
    }
    () async {
      for (final bot in _bots) {
        await bot.leave();
      }
      await advertiser?.stop();
      await client.leave();
      await host?.close();
    }();
    super.dispose();
  }
}
