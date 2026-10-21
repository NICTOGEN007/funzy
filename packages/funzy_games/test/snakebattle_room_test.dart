import 'dart:async';

import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';
import 'package:test/test.dart';

Future<void> until(bool Function() cond, {String? what}) async {
  final end = DateTime.now().add(const Duration(seconds: 5));
  while (!cond()) {
    if (DateTime.now().isAfter(end)) {
      fail('timed out waiting for ${what ?? 'condition'}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  late RoomHost host;
  late LoopbackHostTransport remote;
  late RoomClient hostUi;

  setUp(() async {
    host = RoomHost(code: 'SNAKES', games: const [SnakeBattle()]);
    remote = LoopbackHostTransport();
    host.addTransport(remote);
    hostUi = host.createLocalClient('Host');
    await hostUi.connect();
    await until(() => hostUi.playerId != null);
  });

  tearDown(() => host.close());

  Future<RoomClient> join(String name) async {
    final c = RoomClient(remote.createClient(), name: name);
    await c.connect();
    await until(() => c.playerId != null);
    c.setReady(true);
    return c;
  }

  Future<void> start() async {
    hostUi.pickGame('snakebattle');
    await until(() => hostUi.players.every((p) => p.isHost || p.ready));
    hostUi.startGame();
    await until(() => hostUi.session?.latestState != null, what: 'game start');
  }

  Map<String, dynamic> mine(RoomClient c) =>
      (c.session!.latestState!['snakes'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((s) => s['id'] == c.playerId);

  test('a lone host cannot start; two to six players can', () async {
    hostUi.pickGame('snakebattle');
    hostUi.startGame();
    await until(() => hostUi.lastError?['code'] == 'bad_player_count');
    expect(hostUi.lastError!['message'], contains('2-6 players'));

    final guests = [
      for (final n in ['Bob', 'Cy', 'Di', 'Ed', 'Flo']) await join(n)
    ];
    await until(() => hostUi.players.length == 6);
    await until(() => hostUi.players.every((p) => p.isHost || p.ready));
    hostUi.setOptions({'roundsToWin': 3, 'speed': 2});
    await until(() => guests.last.options['speed'] == 2);
    hostUi.startGame();
    await until(() => guests.last.session?.latestState != null, what: 'start');

    final s = guests.last.session!.latestState!;
    expect((s['snakes'] as List), hasLength(6));
    expect(s['target'], 3);
    expect(s['step'], SnakeArena.stepSeconds[2]);
    expect(s['phase'], 'countdown');
  });

  test('a seventh player cannot join a started room', () async {
    final bob = await join('Bob');
    await start();
    final late = RoomClient(remote.createClient(), name: 'Late');
    await late.connect();
    await until(() => late.closedReason != null || late.lastError != null);
    expect(late.lastError?['code'], 'in_progress');
    expect(bob.session, isNotNull);
  });

  test('snapshots stream at the tick rate and a turn reaches the snake',
      () async {
    final bob = await join('Bob');
    await start();
    await until(() => bob.session?.latestState != null);

    var snapshots = 0;
    final sub = bob.session!.states.listen((_) => snapshots++);
    await Future<void>.delayed(const Duration(seconds: 1));
    await sub.cancel();
    expect(snapshots, inInclusiveRange(14, 26), reason: 'about 20 per second');

    // Both start heading up or down, so turning right is always allowed.
    bob.session!.sendAction({'type': 'turn', 'dir': 'r'});
    await until(() => mine(bob)['nd'] == 'r' || mine(bob)['d'] == 'r',
        what: 'turn queued');
  });

  test('snakes really move once the countdown ends', () async {
    final bob = await join('Bob');
    await start();
    final before = List<int>.from(mine(bob)['c'] as List);
    await until(() => bob.session!.latestState!['phase'] == 'play',
        what: 'play');
    await until(() {
      final now = (mine(bob)['c'] as List).cast<int>();
      return now.first != before.first;
    }, what: 'the head to move');
  });

  test('a bad action is refused and the game carries on', () async {
    final bob = await join('Bob');
    await start();
    bob.session!.sendAction({'type': 'turn', 'dir': 'sideways'});
    await until(() => bob.lastError?['code'] == 'invalid_action');
    expect(host.phase, RoomPhase.playing);
  });

  test('1v1: when the other player leaves for good the stayer wins', () async {
    final bob = await join('Bob');
    await start();
    await bob.leave();
    await until(() => hostUi.session?.result != null, what: 'result');
    expect(hostUi.session!.result!.winners, [hostUi.playerId]);
    expect(hostUi.session!.result!.reason, 'opponent_left');
  });

  test('with three players, one leaving does not end the game', () async {
    final bob = await join('Bob');
    final cy = await join('Cy');
    await start();
    await bob.leave();
    await until(
        () => (hostUi.session!.latestState!['snakes'] as List).length == 2,
        what: 'bob removed');
    expect(hostUi.session!.result, isNull);
    expect(host.phase, RoomPhase.playing);
    expect(cy.session, isNotNull);
  });

  test('the match freezes while a player is reconnecting', () async {
    final t = remote.createClient();
    final bob = RoomClient(
      t,
      name: 'Bob',
      reconnect: remote.createClient,
      reconnectDelay: const Duration(milliseconds: 800),
      maxReconnectAttempts: 3,
    );
    await bob.connect();
    await until(() => bob.playerId != null);
    bob.setReady(true);
    await start();
    num clock() => hostUi.session!.latestState!['t'] as num;
    await until(() => clock() > 0.2);

    await t.close();
    await until(() => hostUi.players.any((p) => !p.connected));
    await Future<void>.delayed(const Duration(milliseconds: 150));
    final frozen = clock();
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(clock(), frozen, reason: 'game time stands still while Bob is out');

    await until(() => hostUi.players.every((p) => p.connected));
    await until(() => clock() > frozen + 0.2, what: 'play resumes');
  });

  test('over LAN: a guest steers and sees the host\'s snake too', () async {
    final lan = LanHostTransport();
    await lan.start();
    host.addTransport(lan);
    final guest = RoomClient(
        LanClientTransport(Uri.parse('ws://127.0.0.1:${lan.port}')),
        name: 'Guest');
    await guest.connect();
    await until(() => guest.playerId != null);
    guest.setReady(true);
    await start();
    await until(() => guest.session?.latestState != null);

    expect(guest.session!.latestState!['snakes'], hasLength(2));
    guest.session!.sendAction({'type': 'turn', 'dir': 'l'});
    await until(() => mine(guest)['nd'] == 'l' || mine(guest)['d'] == 'l',
        what: 'turn over the socket');
    await guest.leave();
  });
}
