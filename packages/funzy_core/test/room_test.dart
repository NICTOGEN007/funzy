import 'dart:async';

import 'package:funzy_core/funzy_core.dart';
import 'package:test/test.dart';

/// Turn-based toy: first player to send `{hit: true}` wins.
class _FirstHit extends GameDefinition {
  const _FirstHit();
  @override
  String get id => 'firsthit';
  @override
  String get name => 'First Hit';
  @override
  int get minPlayers => 2;
  @override
  int get maxPlayers => 3;
  @override
  SyncMode get syncMode => SyncMode.turnBased;
  @override
  GameLogic createLogic(
    List<PlayerInfo> players,
    int seed,
    Map<String, dynamic> options,
  ) =>
      _FirstHitLogic();
}

class _FirstHitLogic extends GameLogic {
  GameResult? _r;
  @override
  GameResult? get result => _r;
  @override
  void onAction(String playerId, Map<String, dynamic> action) {
    if (action['hit'] != true) throw const InvalidActionException('nope');
    _r = GameResult(winners: [playerId]);
  }

  @override
  Map<String, dynamic> stateFor(String playerId) => {'you': playerId};
}

/// Realtime toy: counts ticks, ends after [ticks] of them.
class _Ticker extends GameDefinition {
  const _Ticker();
  @override
  String get id => 'ticker';
  @override
  String get name => 'Ticker';
  @override
  int get minPlayers => 1;
  @override
  int get maxPlayers => 2;
  @override
  SyncMode get syncMode => SyncMode.realtime;
  @override
  int get tickHz => 100;
  @override
  GameLogic createLogic(
    List<PlayerInfo> players,
    int seed,
    Map<String, dynamic> options,
  ) =>
      _TickerLogic();
}

class _TickerLogic extends GameLogic {
  int ticks = 0;
  @override
  GameResult? get result =>
      ticks >= 5 ? const GameResult(reason: 'done') : null;
  @override
  void onAction(String playerId, Map<String, dynamic> action) {}
  @override
  void tick(Duration dt) => ticks++;
  @override
  Map<String, dynamic> stateFor(String playerId) => {'ticks': ticks};
}

/// Realtime toy that never ends: not a lone pair, freezes while someone is
/// offline, and echoes the lobby options it was started with.
class _Open extends GameDefinition {
  const _Open();
  @override
  String get id => 'open';
  @override
  String get name => 'Open';
  @override
  int get minPlayers => 1;
  @override
  int get maxPlayers => 3;
  @override
  SyncMode get syncMode => SyncMode.realtime;
  @override
  int get tickHz => 100;
  @override
  bool acceptsPlayerCount(int count) => count != 2;
  @override
  String get playerCountHint => '1 or 3 players';
  @override
  bool get pauseWhenDisconnected => true;
  @override
  GameLogic createLogic(
    List<PlayerInfo> players,
    int seed,
    Map<String, dynamic> options,
  ) =>
      _OpenLogic(options);
}

class _OpenLogic extends GameLogic {
  _OpenLogic(this.options);
  final Map<String, dynamic> options;
  int ticks = 0;
  @override
  GameResult? get result => null;
  @override
  void onAction(String playerId, Map<String, dynamic> action) {}
  @override
  void tick(Duration dt) => ticks++;
  @override
  Map<String, dynamic> stateFor(String playerId) =>
      {'ticks': ticks, 'options': options};
}

Future<void> until(bool Function() cond, {String? what}) async {
  final end = DateTime.now().add(const Duration(seconds: 3));
  while (!cond()) {
    if (DateTime.now().isAfter(end)) {
      fail('timed out waiting for ${what ?? 'condition'}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  late RoomHost host;
  late RoomClient hostUi;
  late LoopbackHostTransport remote;

  setUp(() async {
    host = RoomHost(
      code: 'ABC123',
      games: const [_FirstHit(), _Ticker(), _Open()],
      reconnectGrace: const Duration(milliseconds: 400),
    );
    remote = LoopbackHostTransport();
    host.addTransport(remote);
    hostUi = host.createLocalClient('Host');
    await hostUi.connect();
    await until(() => hostUi.playerId != null, what: 'host welcome');
  });

  tearDown(() => host.close());

  Future<RoomClient> join(String name) async {
    final c = RoomClient(remote.createClient(), name: name);
    await c.connect();
    await until(() => c.playerId != null, what: '$name welcome');
    return c;
  }

  test('host is flagged host, joiners are not; lobby lists everyone', () async {
    final bob = await join('Bob');
    await until(() => hostUi.players.length == 2, what: 'lobby');
    expect(hostUi.isHost, isTrue);
    expect(bob.isHost, isFalse);
    expect(bob.players.map((p) => p.name), ['Host', 'Bob']);
    expect(bob.code, 'ABC123');
  });

  test('only the host can pick and start; start needs everyone ready',
      () async {
    final bob = await join('Bob');
    bob.pickGame('firsthit');
    await until(() => bob.lastError?['code'] == 'host_only');

    hostUi.pickGame('firsthit');
    await until(() => bob.pickedGameId == 'firsthit');

    hostUi.startGame();
    await until(() => hostUi.lastError?['code'] == 'not_ready');
    expect(host.phase, RoomPhase.lobby);

    bob.setReady(true);
    await until(
        () => hostUi.players.any((p) => p.id == bob.playerId && p.ready));
    hostUi.startGame();
    await until(() => bob.session != null && hostUi.session != null);
    expect(host.phase, RoomPhase.playing);
  });

  test('player-count limits are enforced', () async {
    hostUi.pickGame('firsthit');
    await until(() => hostUi.pickedGameId == 'firsthit');
    hostUi.startGame();
    await until(() => hostUi.lastError?['code'] == 'bad_player_count');
  });

  test(
      'turn-based flow: invalid action only reaches sender, result ends game, '
      'toLobby resets', () async {
    final bob = await join('Bob');
    hostUi.pickGame('firsthit');
    bob.setReady(true);
    await until(() => bob.pickedGameId == 'firsthit');
    hostUi.startGame();
    await until(() => bob.session?.latestState != null, what: 'first state');
    expect(bob.session!.latestState, {'you': bob.playerId});
    expect(hostUi.session!.latestState, {'you': hostUi.playerId});

    bob.session!.sendAction({'hit': false});
    await until(() => bob.lastError?['code'] == 'invalid_action');
    expect(hostUi.lastError, isNull);

    bob.session!.sendAction({'hit': true});
    await until(
        () => hostUi.session?.result != null && bob.session?.result != null);
    expect(bob.session!.result!.winners, [bob.playerId]);
    expect(host.phase, RoomPhase.ended);

    hostUi.returnToLobby();
    await until(() => bob.phase == 'lobby' && bob.session == null);
    expect(bob.players.every((p) => !p.ready), isTrue);
  });

  test('rematch restarts the same game without re-readying', () async {
    final bob = await join('Bob');
    hostUi.pickGame('firsthit');
    bob.setReady(true);
    await until(() => bob.pickedGameId == 'firsthit');
    hostUi.startGame();
    await until(() => bob.session != null);
    final first = bob.session!;
    bob.session!.sendAction({'hit': true});
    await until(
        () => bob.session?.result != null && hostUi.session?.result != null);

    bob.rematch();
    await until(() => bob.lastError?['code'] == 'host_only');

    hostUi.rematch();
    await until(
        () =>
            bob.session != null &&
            !identical(bob.session, first) &&
            hostUi.session?.result == null,
        what: 'new session');
    expect(host.phase, RoomPhase.playing);
    expect(bob.session!.result, isNull);
    expect(bob.lastResult, isNull);
    await until(() => bob.session!.latestState != null);

    hostUi.session!.sendAction({'hit': true});
    await until(() => bob.session?.result?.winners.first == hostUi.playerId);
  });

  test('rematch is refused when too few players remain', () async {
    final bob = await join('Bob');
    hostUi.pickGame('firsthit');
    bob.setReady(true);
    await until(() => bob.pickedGameId == 'firsthit');
    hostUi.startGame();
    await until(() => bob.session != null);
    bob.session!.sendAction({'hit': true});
    await until(() => hostUi.session?.result != null);
    await bob.leave();
    await until(() => hostUi.players.length == 1);

    hostUi.rematch();
    await until(() => hostUi.lastError?['code'] == 'bad_player_count');
    expect(host.phase, RoomPhase.ended);
  });

  test('realtime games get snapshots from the tick loop', () async {
    hostUi.pickGame('ticker');
    await until(() => hostUi.pickedGameId == 'ticker');
    final snapshots = <int>[];
    hostUi.changes.listen((_) {
      final s = hostUi.session?.latestState;
      if (s != null) snapshots.add(s['ticks'] as int);
    });
    hostUi.startGame();
    await until(() => hostUi.session?.result != null, what: 'ticker result');
    expect(snapshots, containsAllInOrder([1, 2, 3, 4, 5]));
  });

  test('client leaving mid-game below the minimum abandons the game', () async {
    final bob = await join('Bob');
    hostUi.pickGame('firsthit');
    bob.setReady(true);
    await until(() => bob.pickedGameId == 'firsthit');
    hostUi.startGame();
    await until(() => hostUi.session != null);

    await bob.leave();
    await until(() => hostUi.session?.result != null);
    expect(hostUi.session!.result!.reason, 'player_left');
    expect(hostUi.players.map((p) => p.name), ['Host']);
  });

  test('host leaving closes the room for everyone', () async {
    final bob = await join('Bob');
    await hostUi.leave();
    await until(() => bob.isClosed);
    expect(bob.closedReason, 'host_left');
    await host.done;
  });

  test('joining a room in progress is refused', () async {
    final bob = await join('Bob');
    hostUi.pickGame('firsthit');
    bob.setReady(true);
    await until(() => bob.pickedGameId == 'firsthit');
    hostUi.startGame();
    await until(() => hostUi.session != null);

    final late = RoomClient(remote.createClient(), name: 'Late');
    await late.connect();
    await until(() => late.lastError?['code'] == 'in_progress');
    expect(late.playerId, isNull);
  });

  group('lobby options and player counts', () {
    test('only the host sets options; everyone sees them; they reach the game',
        () async {
      final bob = await join('Bob');
      final cy = await join('Cy');
      hostUi.pickGame('open');
      await until(() => bob.pickedGameId == 'open');

      bob.setOptions({'goals': 3});
      await until(() => bob.lastError?['code'] == 'host_only');

      hostUi.setOptions({'goals': 5, 'mode': 'fast'});
      await until(() => cy.options['goals'] == 5, what: 'options broadcast');
      hostUi.setOptions({'mode': null}); // null removes a key
      await until(() => !cy.options.containsKey('mode'));
      expect(cy.options, {'goals': 5});

      bob.setReady(true);
      cy.setReady(true);
      await until(() => hostUi.players.every((p) => p.isHost || p.ready));
      hostUi.startGame();
      await until(() => cy.session?.latestState != null, what: 'game start');
      expect(cy.session!.latestState!['options'], {'goals': 5});
    });

    test('options are dropped when a different game is picked', () async {
      hostUi.pickGame('open');
      hostUi.setOptions({'goals': 5});
      await until(() => hostUi.options['goals'] == 5);
      hostUi.pickGame('open'); // same game keeps them
      hostUi.pickGame('firsthit');
      await until(() => hostUi.pickedGameId == 'firsthit');
      expect(hostUi.options, isEmpty);
    });

    test('a game can refuse a player count and says why', () async {
      final bob = await join('Bob');
      hostUi.pickGame('open');
      bob.setReady(true);
      await until(() => bob.pickedGameId == 'open');
      hostUi.startGame(); // two players: the toy refuses 2
      await until(() => hostUi.lastError?['code'] == 'bad_player_count');
      expect(hostUi.lastError!['message'], contains('1 or 3 players'));
      expect(host.phase, RoomPhase.lobby);
    });
  });

  group('reconnect', () {
    Future<(RoomClient, LoopbackClientTransport)> joinResilient(String name,
        {bool canReconnect = true}) async {
      final t = remote.createClient();
      final c = RoomClient(
        t,
        name: name,
        reconnect: canReconnect ? remote.createClient : null,
        reconnectDelay: const Duration(milliseconds: 10),
        maxReconnectAttempts: 3,
      );
      await c.connect();
      await until(() => c.playerId != null, what: '$name welcome');
      return (c, t);
    }

    Future<void> startFirstHit(RoomClient bob) async {
      hostUi.pickGame('firsthit');
      bob.setReady(true);
      await until(() => bob.pickedGameId == 'firsthit');
      hostUi.startGame();
      await until(() => bob.session?.latestState != null);
    }

    test('a dropped player keeps their slot and resumes the same game',
        () async {
      final (bob, link) = await joinResilient('Bob');
      await startFirstHit(bob);
      final bobId = bob.playerId;
      final session = bob.session;

      await link.close(); // connection dies without a goodbye
      await until(() => hostUi.players.any((p) => !p.connected),
          what: 'host marks Bob disconnected');
      expect(host.phase, RoomPhase.playing);
      await until(
          () => bob.playerId == bobId && !bob.reconnecting && !bob.isClosed,
          what: 'Bob back');
      await until(() => hostUi.players.every((p) => p.connected));

      expect(bob.playerId, bobId, reason: 'same identity after rejoin');
      expect(identical(bob.session, session), isTrue,
          reason: 'same round keeps the session object');
      expect(bob.session!.latestState, {'you': bobId});

      bob.session!.sendAction({'hit': true});
      await until(() => hostUi.session?.result?.winners.first == bobId);
    });

    test('a player who misses the grace period is dropped from the game',
        () async {
      final (bob, link) = await joinResilient('Bob', canReconnect: false);
      await startFirstHit(bob);

      await link.close();
      await until(() => hostUi.players.any((p) => !p.connected));
      await until(() => hostUi.session?.result != null, what: 'grace expiry');
      expect(hostUi.session!.result!.reason, 'player_left');
      expect(hostUi.players.map((p) => p.name), ['Host']);
      expect(bob.closedReason, 'disconnected');
    });

    test('a game that pauses on disconnect freezes until the player is back',
        () async {
      final t = remote.createClient();
      final bob = RoomClient(
        t,
        name: 'Bob',
        reconnect: remote.createClient,
        reconnectDelay: const Duration(milliseconds: 150),
        maxReconnectAttempts: 3,
      );
      await bob.connect();
      await until(() => bob.playerId != null);
      final cy = await join('Cy');
      hostUi.pickGame('open');
      bob.setReady(true);
      cy.setReady(true);
      await until(() => hostUi.players.every((p) => p.isHost || p.ready));
      hostUi.startGame();
      int ticks() => (hostUi.session?.latestState?['ticks'] as int?) ?? 0;
      await until(() => ticks() > 3, what: 'running');

      await t.close();
      await until(() => hostUi.players.any((p) => !p.connected));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      final frozen = ticks();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(ticks(), frozen, reason: 'no ticks while Bob is offline');

      await until(() => hostUi.players.every((p) => p.connected),
          what: 'Bob back');
      await until(() => ticks() > frozen + 3, what: 'resumed');
    });

    test('a client that cannot get back gives up after its attempts', () async {
      final t = remote.createClient();
      final bob = RoomClient(
        t,
        name: 'Bob',
        reconnect: () => throw StateError('network down'),
        reconnectDelay: const Duration(milliseconds: 5),
        maxReconnectAttempts: 2,
      );
      await bob.connect();
      await until(() => bob.playerId != null);
      await startFirstHit(bob);

      await t.close();
      await until(() => bob.reconnecting, what: 'reconnecting flag');
      await until(() => bob.isClosed, what: 'gave up');
      expect(bob.closedReason, 'disconnected');
      expect(bob.reconnecting, isFalse);
    });

    test('leaving on purpose frees the slot immediately', () async {
      final (bob, _) = await joinResilient('Bob');
      await startFirstHit(bob);
      await bob.leave();
      await until(() => hostUi.session?.result != null);
      expect(hostUi.players.length, 1);
    });

    test('in the lobby a drop frees the slot; the rejoin is a fresh join',
        () async {
      final (bob, link) = await joinResilient('Bob');
      await until(() => hostUi.players.length == 2);
      final oldId = bob.playerId;

      await link.close();
      await until(() => bob.playerId != oldId && !bob.reconnecting,
          what: 'fresh join');
      await until(() => hostUi.players.length == 2);
      expect(hostUi.players.any((p) => p.id == oldId), isFalse);
    });

    test('a wrong token cannot take over a player', () async {
      final (bob, _) = await joinResilient('Bob');
      await startFirstHit(bob);
      final thief = RoomClient(remote.createClient(), name: 'Thief');
      await thief.connect();
      await until(() => thief.lastError?['code'] == 'in_progress');
      expect(thief.playerId, isNull);
      expect(bob.session!.latestState, {'you': bob.playerId});
    });

    test('rematch waits while a player is disconnected', () async {
      final (bob, link) = await joinResilient('Bob', canReconnect: false);
      await startFirstHit(bob);
      bob.session!.sendAction({'hit': true});
      await until(() => hostUi.session?.result != null);

      await link.close();
      await until(() => hostUi.players.any((p) => !p.connected));
      hostUi.rematch();
      await until(() => hostUi.lastError?['code'] == 'player_disconnected');
    });
  });
}
