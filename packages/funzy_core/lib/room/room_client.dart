import 'dart:async';

import '../game/game.dart';
import '../protocol/envelope.dart';
import '../transport/transport.dart';

/// What a game view sees: the latest state for the local player and a way
/// to send actions. Created by [RoomClient] when a game starts.
class GameSession {
  GameSession._(this._client, this.gameId, this.players, this.seed, this.round);

  final RoomClient _client;
  final String gameId;

  /// Which game start this is (a rematch is a new round). Lets a reconnect
  /// tell "same game, resend" from "new game".
  final int round;
  final List<PlayerInfo> players;
  final int seed;

  Map<String, dynamic>? _state;
  GameResult? _result;
  final _states = StreamController<Map<String, dynamic>>.broadcast();

  String get localPlayerId => _client.playerId!;
  Map<String, dynamic>? get latestState => _state;
  GameResult? get result => _result;
  Stream<Map<String, dynamic>> get states => _states.stream;

  void sendAction(Map<String, dynamic> action) =>
      _client._send(Msg.action, action);

  PlayerInfo? player(String id) {
    for (final p in players) {
      if (p.id == id) return p;
    }
    return null;
  }
}

/// A player's connection to a [RoomHost]. Exposes plain fields plus a
/// [changes] stream; the Flutter app wraps this in its own notifier.
class RoomClient {
  /// [reconnect], when given, builds a fresh transport to the same host. The
  /// client then rides out dropped connections by rejoining with its token
  /// instead of closing.
  RoomClient(
    this._transport, {
    required this.name,
    this.reconnect,
    this.maxReconnectAttempts = 8,
    this.reconnectDelay = const Duration(seconds: 1),
  });

  ClientTransport _transport;
  final String name;
  final ClientTransport Function()? reconnect;
  final int maxReconnectAttempts;
  final Duration reconnectDelay;

  String? playerId;
  String? code;
  String phase = 'lobby';
  String? pickedGameId;
  List<PlayerInfo> players = const [];

  /// Host-chosen settings for the picked game (see [setOptions]).
  Map<String, dynamic> options = const {};
  GameResult? lastResult;
  GameSession? session;

  /// Last error the host sent us (`{code, message}`), if any.
  Map<String, dynamic>? lastError;

  /// Set once the connection is gone for good (`host_left`, `closed`, ...).
  String? closedReason;
  bool get isClosed => closedReason != null;

  /// True while trying to get back into the room after a dropped connection.
  bool reconnecting = false;

  String? _token;
  bool _leaving = false;
  Completer<bool>? _attempt;
  int _seq = 0;
  StreamSubscription<Envelope>? _sub;
  final _changes = StreamController<void>.broadcast();

  Stream<void> get changes => _changes.stream;

  bool get isHost => players.any((p) => p.id == playerId && p.isHost);

  Future<void> connect() => _open();

  Future<void> _open() async {
    // Subscribe before connecting so the early welcome can't be missed.
    _sub = _transport.messages.listen(_onMessage, onDone: _onDone);
    await _transport.connect();
    _send(Msg.hello, {'name': name, if (_token != null) 'token': _token});
  }

  void _onDone() {
    final attempt = _attempt;
    if (attempt != null && !attempt.isCompleted) {
      attempt.complete(false); // the retry in flight died
      return;
    }
    if (closedReason != null || _leaving) return;
    if (reconnect != null && _token != null) {
      _reconnectLoop();
    } else {
      closedReason = 'disconnected';
      _notify();
    }
  }

  Future<void> _reconnectLoop() async {
    if (reconnecting) return;
    reconnecting = true;
    _notify();
    for (var i = 1; i <= maxReconnectAttempts; i++) {
      await Future<void>.delayed(reconnectDelay * i);
      if (_leaving || closedReason != null) break;

      final attempt = _attempt = Completer<bool>();
      try {
        await _sub?.cancel();
        _transport.close().ignore();
        _transport = reconnect!();
        await _open();
      } catch (_) {
        if (!attempt.isCompleted) attempt.complete(false);
      }
      final ok = await attempt.future
          .timeout(const Duration(seconds: 5), onTimeout: () => false);
      _attempt = null;
      if (ok) return; // the welcome handler cleared `reconnecting`
    }
    reconnecting = false;
    if (!_leaving) closedReason ??= 'disconnected';
    _notify();
  }

  void setReady(bool ready) => _send(Msg.ready, {'ready': ready});
  void pickGame(String gameId) => _send(Msg.pickGame, {'gameId': gameId});

  /// Host only. Keys set to null are removed.
  void setOptions(Map<String, dynamic> changes) =>
      _send(Msg.setOptions, {'options': changes});
  void startGame() => _send(Msg.start, {});
  void returnToLobby() => _send(Msg.toLobby, {});
  void rematch() => _send(Msg.rematch, {});

  Future<void> leave() async {
    _leaving = true;
    if (!isClosed) _send(Msg.bye, {});
    closedReason ??= 'left';
    await _sub?.cancel();
    await _transport.close();
    _notify();
  }

  void _send(String type, Map<String, dynamic> data) =>
      _transport.send(Envelope(type, seq: _seq++, data: data));

  void _onMessage(Envelope e) {
    switch (e.type) {
      case Msg.welcome:
        playerId = e.data['playerId'] as String;
        code = e.data['code'] as String;
        _token = e.data['token'] as String?;
        if (reconnecting) {
          reconnecting = false;
          _attempt?.complete(true);
        }
      case Msg.lobby:
        phase = e.data['phase'] as String;
        pickedGameId = e.data['gameId'] as String?;
        options = (e.data['options'] as Map<String, dynamic>?) ?? const {};
        players = [
          for (final p
              in (e.data['players'] as List).cast<Map<String, dynamic>>())
            PlayerInfo.fromJson(p)
        ];
        final r = e.data['result'] as Map<String, dynamic>?;
        lastResult = r == null ? null : GameResult.fromJson(r);
        if (phase == 'lobby') session = null;
      case Msg.gameStart:
        // A reconnect re-sends the current round; keep the session we have.
        final round = e.data['round'] as int;
        if (session?.round == round) break;
        session = GameSession._(
          this,
          e.data['gameId'] as String,
          [
            for (final p
                in (e.data['players'] as List).cast<Map<String, dynamic>>())
              PlayerInfo.fromJson(p)
          ],
          e.data['seed'] as int,
          round,
        );
      case Msg.state || Msg.snapshot:
        final s = session;
        if (s == null) return;
        s._state = e.data;
        s._states.add(e.data);
      case Msg.result:
        final r = GameResult.fromJson(e.data);
        lastResult = r;
        session?._result = r;
      case Msg.error:
        lastError = e.data;
      case Msg.ping:
        break;
      case Msg.bye:
        closedReason = e.data['reason'] as String? ?? 'closed';
    }
    _notify();
  }

  void _notify() {
    if (!_changes.isClosed) _changes.add(null);
  }
}
