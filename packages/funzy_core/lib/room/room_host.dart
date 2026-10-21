import 'dart:async';
import 'dart:math';

import '../game/game.dart';
import '../protocol/envelope.dart';
import '../transport/loopback.dart';
import '../transport/transport.dart';
import 'room_client.dart';

enum RoomPhase { lobby, playing, ended }

class _Peer {
  _Peer(this.transport, this.peerId);
  final HostTransport transport;
  final String peerId;
  String? playerId;
  int outSeq = 0;

  /// Set when the peer said goodbye, so its slot is freed without a grace
  /// period.
  bool leaving = false;
}

/// The authoritative side of a room. Runs on the host's phone; every player,
/// including the host's own UI, is just a peer on some [HostTransport].
class RoomHost {
  RoomHost({
    required this.code,
    required List<GameDefinition> games,
    this.maxPlayers = 8,
    this.reconnectGrace = const Duration(seconds: 20),
    Random? random,
  })  : _games = {for (final g in games) g.id: g},
        _random = random ?? Random() {
    _local = LoopbackHostTransport();
    addTransport(_local);
  }

  final String code;
  final int maxPlayers;

  /// How long a dropped player's slot is held once a game has started.
  final Duration reconnectGrace;
  final Map<String, GameDefinition> _games;
  final Random _random;
  late final LoopbackHostTransport _local;

  final _transports = <HostTransport>[];
  final _subs = <StreamSubscription<void>>[];
  final _peers = <String, _Peer>{}; // key: '<transport index>/<peerId>'
  final _players = <String, PlayerInfo>{}; // key: playerId, insertion-ordered
  final _playerPeer = <String, _Peer>{};
  final _tokens = <String, String>{}; // reconnect token -> playerId
  final _graceTimers = <String, Timer>{};
  _Peer? _hostPeer;
  int _nextPlayer = 1;

  RoomPhase _phase = RoomPhase.lobby;
  GameDefinition? _picked;
  final _options = <String, dynamic>{}; // lobby settings for the picked game
  GameLogic? _logic;
  List<PlayerInfo> _inGame = const [];
  int _seed = 0;
  int _round = 0;
  GameResult? _lastResult;
  Timer? _ticker;
  final _stopwatch = Stopwatch();
  final _closed = Completer<void>();

  RoomPhase get phase => _phase;
  List<PlayerInfo> get players => List.unmodifiable(_players.values);
  Future<void> get done => _closed.future;

  /// A client for the host's own UI. The first player to say hello over the
  /// private loopback transport is the host, so call this once.
  RoomClient createLocalClient(String name) {
    return RoomClient(_local.createClient(), name: name);
  }

  /// Serve another medium (LAN, WebRTC) in the same room.
  void addTransport(HostTransport transport) {
    final index = _transports.length;
    _transports.add(transport);
    String key(String id) => '$index/$id';
    _subs.add(transport.peerConnected.listen((id) {
      _peers.putIfAbsent(key(id), () => _Peer(transport, id));
    }));
    _subs.add(transport.peerDisconnected.listen((id) {
      final peer = _peers.remove(key(id));
      if (peer != null) _onPeerLeft(peer);
    }));
    _subs.add(transport.messages.listen((m) {
      final peer =
          _peers.putIfAbsent(key(m.peerId), () => _Peer(transport, m.peerId));
      _onMessage(peer, m.envelope);
    }));
  }

  // ---- inbound -----------------------------------------------------------

  void _onMessage(_Peer peer, Envelope e) {
    if (e.type == Msg.hello) return _onHello(peer, e);
    final playerId = peer.playerId;
    if (playerId == null) return; // must say hello first
    final isHost = identical(peer, _hostPeer);

    switch (e.type) {
      case Msg.ready:
        if (_phase != RoomPhase.lobby) return;
        _players[playerId] =
            _players[playerId]!.copyWith(ready: e.data['ready'] == true);
        _broadcastLobby();
      case Msg.pickGame:
        if (!isHost) return _reject(peer, 'host_only', 'Only the host picks');
        if (_phase != RoomPhase.lobby) return;
        final id = e.data['gameId'];
        if (id is! String || !_games.containsKey(id)) {
          return _reject(peer, 'unknown_game', 'Unknown game');
        }
        if (_picked?.id != id) _options.clear();
        _picked = _games[id];
        _broadcastLobby();
      case Msg.setOptions:
        if (!isHost) {
          return _reject(peer, 'host_only', 'Only the host sets options');
        }
        if (_phase == RoomPhase.playing) return;
        final changes = e.data['options'];
        if (changes is! Map<String, dynamic>) return;
        for (final entry in changes.entries) {
          if (entry.value == null) {
            _options.remove(entry.key);
          } else {
            _options[entry.key] = entry.value;
          }
        }
        _broadcastLobby();
      case Msg.start:
        if (!isHost) return _reject(peer, 'host_only', 'Only the host starts');
        _startGame(peer);
      case Msg.rematch:
        if (!isHost) {
          return _reject(peer, 'host_only', 'Only the host restarts');
        }
        if (_phase != RoomPhase.ended) return;
        _startGame(peer, rematch: true);
      case Msg.action:
        _onAction(peer, playerId, e);
      case Msg.toLobby:
        if (!isHost) return _reject(peer, 'host_only', 'Only the host returns');
        if (_phase != RoomPhase.ended) return;
        _phase = RoomPhase.lobby;
        _logic = null;
        _lastResult = null;
        for (final id in _players.keys.toList()) {
          if (_players[id]!.connected) {
            _players[id] = _players[id]!.copyWith(ready: false);
          } else {
            _forget(id); // never made it back before the lobby reopened
          }
        }
        _broadcastLobby();
      case Msg.ping:
        _send(peer, Msg.ping, e.data);
      case Msg.bye:
        peer.leaving = true;
        peer.transport.disconnect(peer.peerId);
    }
  }

  void _onHello(_Peer peer, Envelope e) {
    if (peer.playerId != null) return;
    final token = e.data['token'];
    final returning = token is String ? _tokens[token] : null;
    if (returning != null && _players.containsKey(returning)) {
      return _rejoin(peer, returning, token as String);
    }
    if (_phase != RoomPhase.lobby) {
      return _reject(peer, 'in_progress', 'Game already started', drop: true);
    }
    if (_players.length >= maxPlayers) {
      return _reject(peer, 'room_full', 'Room is full', drop: true);
    }
    final isHost = _hostPeer == null && identical(peer.transport, _local);
    final playerId = 'p${_nextPlayer++}';
    final name = (e.data['name'] as String?)?.trim();
    peer.playerId = playerId;
    _playerPeer[playerId] = peer;
    if (isHost) _hostPeer = peer;
    _players[playerId] = PlayerInfo(
      id: playerId,
      name: name == null || name.isEmpty ? 'Player $playerId' : name,
      isHost: isHost,
    );
    final newToken = _newToken();
    _tokens[newToken] = playerId;
    _send(peer, Msg.welcome,
        {'playerId': playerId, 'code': code, 'token': newToken});
    _broadcastLobby();
  }

  /// A known player coming back on a new connection (possibly while the old
  /// one still looks alive to us, e.g. after a Wi-Fi hiccup).
  void _rejoin(_Peer peer, String playerId, String token) {
    _graceTimers.remove(playerId)?.cancel();
    final old = _playerPeer[playerId];
    peer.playerId = playerId;
    _playerPeer[playerId] = peer;
    if (old != null && !identical(old, peer)) {
      old.playerId = null; // ignore anything the stale connection still sends
      old.transport.disconnect(old.peerId);
    }
    _players[playerId] = _players[playerId]!.copyWith(connected: true);

    _send(peer, Msg.welcome,
        {'playerId': playerId, 'code': code, 'token': token});
    if (_phase != RoomPhase.lobby && _picked != null) {
      _send(peer, Msg.gameStart, {
        'gameId': _picked!.id,
        'players': [for (final p in _inGame) p.toJson()],
        'seed': _seed,
        'round': _round,
      });
    }
    _broadcastLobby();
    _sendState(playerId, peer, Msg.state);
    if (_phase == RoomPhase.ended && _lastResult != null) {
      _send(peer, Msg.result, _lastResult!.toJson());
    }
  }

  String _newToken() {
    final r = Random.secure();
    return List.generate(
        16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  /// A rematch replays the picked game with whoever is still in the room;
  /// everyone already agreed to play, so readiness is not checked again.
  void _startGame(_Peer hostPeer, {bool rematch = false}) {
    final def = _picked;
    if (_phase != (rematch ? RoomPhase.ended : RoomPhase.lobby)) return;
    if (def == null) return _reject(hostPeer, 'no_game', 'Pick a game first');
    if (!def.acceptsPlayerCount(_players.length)) {
      return _reject(hostPeer, 'bad_player_count',
          '${def.name} needs ${def.playerCountHint}');
    }
    if (_players.values.any((p) => !p.connected)) {
      return _reject(
          hostPeer, 'player_disconnected', 'Waiting for a player to reconnect');
    }
    if (!rematch && _players.values.any((p) => !p.isHost && !p.ready)) {
      return _reject(hostPeer, 'not_ready', 'Not everyone is ready');
    }

    _lastResult = null;
    _inGame = players;
    _round++;
    final seed = _seed = _random.nextInt(1 << 31);
    _logic = def.createLogic(_inGame, seed, Map.of(_options));
    _phase = RoomPhase.playing;
    _broadcast(Msg.gameStart, {
      'gameId': def.id,
      'players': [for (final p in _inGame) p.toJson()],
      'seed': seed,
      'round': _round,
    });
    _broadcastLobby();
    _broadcastState(Msg.state);
    if (def.syncMode == SyncMode.realtime) _startTicker(def);
    _checkResult();
  }

  void _onAction(_Peer peer, String playerId, Envelope e) {
    final logic = _logic;
    if (_phase != RoomPhase.playing || logic == null) return;
    try {
      logic.onAction(playerId, e.data);
    } on InvalidActionException catch (err) {
      return _reject(peer, 'invalid_action', err.message);
    }
    if (_picked?.syncMode == SyncMode.turnBased) _broadcastState(Msg.state);
    _checkResult();
  }

  // ---- game loop ---------------------------------------------------------

  void _startTicker(GameDefinition def) {
    _stopwatch
      ..reset()
      ..start();
    var last = Duration.zero;
    _ticker =
        Timer.periodic(Duration(microseconds: 1000000 ~/ def.tickHz), (_) {
      final now = _stopwatch.elapsed;
      final paused = def.pauseWhenDisconnected && _inGame.any(_isOffline);
      if (!paused) _logic?.tick(now - last);
      last = now;
      _broadcastState(Msg.snapshot);
      _checkResult();
    });
  }

  bool _isOffline(PlayerInfo p) => _players[p.id]?.connected == false;

  void _checkResult() {
    final logic = _logic;
    if (logic == null || _phase != RoomPhase.playing) return;
    final result = logic.result;
    if (result != null) _endGame(result);
  }

  void _endGame(GameResult result) {
    _ticker?.cancel();
    _ticker = null;
    _stopwatch.stop();
    _lastResult = result;
    _phase = RoomPhase.ended;
    _broadcastState(Msg.state); // final state before the result
    _broadcast(Msg.result, result.toJson());
    _broadcastLobby();
  }

  // ---- disconnects -------------------------------------------------------

  void _onPeerLeft(_Peer peer) {
    final playerId = peer.playerId;
    if (playerId == null) return;
    if (!identical(_playerPeer[playerId], peer)) return; // already replaced
    _playerPeer.remove(playerId);

    if (identical(peer, _hostPeer)) {
      _shutdown('host_left');
      return;
    }
    if (_phase == RoomPhase.lobby ||
        peer.leaving ||
        reconnectGrace == Duration.zero) {
      _dropPlayer(playerId);
      return;
    }
    // Mid-game: hold the slot so the player can come back.
    _players[playerId] = _players[playerId]!.copyWith(connected: false);
    _graceTimers[playerId]?.cancel();
    _graceTimers[playerId] = Timer(reconnectGrace, () => _dropPlayer(playerId));
    _broadcastLobby();
  }

  void _forget(String playerId) {
    _graceTimers.remove(playerId)?.cancel();
    _tokens.removeWhere((_, id) => id == playerId);
    _players.remove(playerId);
  }

  /// A player is gone for good (left, or their grace period ran out).
  void _dropPlayer(String playerId) {
    if (_closed.isCompleted || !_players.containsKey(playerId)) return;
    _forget(playerId);
    if (_phase == RoomPhase.playing) {
      final def = _picked!;
      final inGameIds = {for (final p in _inGame) p.id};
      final remaining = _players.keys.where(inGameIds.contains).length;
      if (remaining < def.minPlayers) {
        // The game may still name a winner (e.g. the opponent who stayed).
        _logic!.onPlayerLeft(playerId);
        _endGame(_logic!.result ?? const GameResult(reason: 'player_left'));
      } else {
        _logic!.onPlayerLeft(playerId);
        if (def.syncMode == SyncMode.turnBased) _broadcastState(Msg.state);
        _checkResult();
      }
    }
    _broadcastLobby();
  }

  Future<void> close() async => _shutdown('closed');

  void _shutdown(String reason) {
    if (_closed.isCompleted) return;
    _ticker?.cancel();
    for (final t in _graceTimers.values) {
      t.cancel();
    }
    _graceTimers.clear();
    _broadcast(Msg.bye, {'reason': reason});
    _closed.complete();
    for (final s in _subs) {
      s.cancel();
    }
    for (final t in _transports) {
      t.close();
    }
  }

  // ---- outbound ----------------------------------------------------------

  void _send(_Peer peer, String type, Map<String, dynamic> data) =>
      peer.transport
          .send(peer.peerId, Envelope(type, seq: peer.outSeq++, data: data));

  void _broadcast(String type, Map<String, dynamic> data) {
    for (final peer in _peers.values.toList()) {
      if (peer.playerId != null) _send(peer, type, data);
    }
  }

  void _broadcastLobby() => _broadcast(Msg.lobby, {
        'code': code,
        'phase': _phase.name,
        'gameId': _picked?.id,
        'options': _options,
        'players': [for (final p in _players.values) p.toJson()],
        'result': _lastResult?.toJson(),
      });

  void _broadcastState(String type) {
    for (final p in _inGame) {
      final peer = _playerPeer[p.id];
      if (peer != null) _sendState(p.id, peer, type);
    }
  }

  void _sendState(String playerId, _Peer peer, String type) {
    final logic = _logic;
    if (logic == null) return;
    _send(peer, type, logic.stateFor(playerId));
  }

  void _reject(_Peer peer, String code, String message, {bool drop = false}) {
    _send(peer, Msg.error, {'code': code, 'message': message});
    if (drop) peer.transport.disconnect(peer.peerId);
  }
}
