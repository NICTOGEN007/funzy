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
    host = RoomHost(code: 'HOCKEY', games: const [GlowHockey()]);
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

  test('three players cannot start; four can, with the host\'s seats',
      () async {
    final bob = await join('Bob');
    final cy = await join('Cy');
    hostUi.pickGame('hockey');
    await until(() => cy.pickedGameId == 'hockey');
    await until(() => hostUi.players.length == 3);
    hostUi.startGame();
    await until(() => hostUi.lastError?['code'] == 'bad_player_count');
    expect(hostUi.lastError!['message'], contains('2 or 4 players'));

    final di = await join('Di');
    await until(() => hostUi.players.length == 4);
    final ids = [for (final p in hostUi.players) p.id];
    // Pair the host with the last joiner instead of the first.
    hostUi.setOptions({
      'pointsToWin': 3,
      'seats': [ids[0], ids[3], ids[1], ids[2]],
    });
    await until(() => di.options['pointsToWin'] == 3);
    await until(() => hostUi.players.every((p) => p.isHost || p.ready));
    hostUi.startGame();
    await until(() => bob.session?.latestState != null, what: 'game start');

    final s = bob.session!.latestState!;
    expect(s['doubles'], isTrue);
    expect(s['target'], 3);
    final teams = {
      for (final m in s['mallets'] as List) m['id']: m['team'],
    };
    expect(teams[ids[0]], teams[ids[3]]);
    expect(teams[ids[1]], teams[ids[2]]);
    expect(teams[ids[0]], isNot(teams[ids[1]]));
    expect(cy.session, isNotNull);
  });

  test('snapshots stream at the tick rate and finger moves reach the mallet',
      () async {
    final bob = await join('Bob');
    hostUi.pickGame('hockey');
    await until(() => bob.pickedGameId == 'hockey');
    await until(() => hostUi.players.every((p) => p.isHost || p.ready));
    hostUi.startGame();
    await until(() => bob.session?.latestState != null);

    var snapshots = 0;
    final sub = bob.session!.states.listen((_) => snapshots++);
    await Future<void>.delayed(const Duration(seconds: 1));
    await sub.cancel();
    expect(snapshots, inInclusiveRange(20, 40), reason: 'about 30 per second');

    final me = bob.playerId!;
    bob.session!.sendAction({'type': 'move', 'x': 0.2, 'y': 1.4});
    await until(() {
      final mallets = bob.session!.latestState!['mallets'] as List;
      final mine = mallets.firstWhere((m) => m['id'] == me);
      final p = mine['p'] as List;
      return (p[0] - 0.2).abs() < 0.02 && (p[1] - 1.4).abs() < 0.02;
    }, what: 'mallet at the finger');

    final t0 = bob.session!.latestState!['t'] as num;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(bob.session!.latestState!['t'] as num, greaterThan(t0));
  });

  test('a bad move is refused and the game carries on', () async {
    final bob = await join('Bob');
    hostUi.pickGame('hockey');
    await until(() => bob.pickedGameId == 'hockey');
    await until(() => hostUi.players.every((p) => p.isHost || p.ready));
    hostUi.startGame();
    await until(() => bob.session?.latestState != null);

    bob.session!.sendAction({'type': 'move', 'x': 'left', 'y': 1});
    await until(() => bob.lastError?['code'] == 'invalid_action');
    expect(host.phase, RoomPhase.playing);
  });

  test('1v1: when the other player leaves for good the stayer wins', () async {
    final bob = await join('Bob');
    hostUi.pickGame('hockey');
    await until(() => bob.pickedGameId == 'hockey');
    await until(() => hostUi.players.every((p) => p.isHost || p.ready));
    hostUi.startGame();
    await until(() => hostUi.session?.latestState != null);

    await bob.leave();
    await until(() => hostUi.session?.result != null, what: 'result');
    expect(hostUi.session!.result!.winners, [hostUi.playerId]);
    expect(hostUi.session!.result!.reason, 'opponent_left');
  });

  test('the match freezes while a player is reconnecting', () async {
    final t = remote.createClient();
    final bob = RoomClient(
      t,
      name: 'Bob',
      reconnect: remote.createClient,
      reconnectDelay: const Duration(milliseconds: 250),
      maxReconnectAttempts: 3,
    );
    await bob.connect();
    await until(() => bob.playerId != null);
    bob.setReady(true);
    hostUi.pickGame('hockey');
    await until(() => hostUi.players.every((p) => p.isHost || p.ready));
    hostUi.startGame();
    await until(() => hostUi.session?.latestState != null);
    num clock() => hostUi.session!.latestState!['t'] as num;
    await until(() => clock() > 0.2);

    await t.close();
    await until(() => hostUi.players.any((p) => !p.connected));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final frozen = clock();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(clock(), frozen, reason: 'game time stands still while Bob is out');

    await until(() => hostUi.players.every((p) => p.connected));
    await until(() => clock() > frozen + 0.2, what: 'play resumes');
  });
}
