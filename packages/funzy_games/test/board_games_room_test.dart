import 'dart:math';

import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';
import 'package:test/test.dart';

Future<void> until(bool Function() cond, {String? what}) async {
  final end = DateTime.now().add(const Duration(seconds: 5));
  while (!cond()) {
    if (DateTime.now().isAfter(end)) {
      fail('timed out waiting for ${what ?? 'condition'}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

Future<(RoomHost, List<RoomClient>)> start(GameDefinition game, int n) async {
  final host = RoomHost(code: 'BRD${game.id.length}$n', games: [game]);
  final remote = LoopbackHostTransport();
  host.addTransport(remote);
  final hostUi = host.createLocalClient('Host');
  await hostUi.connect();
  final guests = <RoomClient>[];
  for (var i = 1; i < n; i++) {
    final c = RoomClient(remote.createClient(), name: 'G$i');
    await c.connect();
    guests.add(c);
  }
  await until(() => hostUi.players.length == n, what: 'everyone joined');
  hostUi.pickGame(game.id);
  for (final g in guests) {
    g.setReady(true);
  }
  await until(() => hostUi.players.every((p) => p.isHost || p.ready));
  hostUi.startGame();
  final all = [hostUi, ...guests];
  await until(() => all.every((c) => c.session?.latestState != null),
      what: 'game started');
  return (host, all);
}

void main() {
  test('Checkers: a move reaches both phones and a bad one is refused',
      () async {
    final (host, all) = await start(const Checkers(), 2);
    final byId = {for (final c in all) c.playerId!: c};
    final s = all[0].session!.latestState!;
    final first = byId[s['first']]!;
    first.session!.sendAction({'from': 5 * 8 + 0, 'to': 4 * 8 + 1});
    await until(
      () => all
          .every((c) => (c.session!.latestState!['last'] as Map?)?['to'] == 33),
      what: 'move everywhere',
    );
    expect(all[1].session!.latestState!['turn'], s['second']);
    first.session!
        .sendAction({'from': 4 * 8 + 1, 'to': 3 * 8 + 0}); // not your turn
    await until(() => first.lastError != null, what: 'a refusal');
    await host.close();
  });

  test('Chess: e2-e4 is seen by both, and resigning ends the game', () async {
    final (host, all) = await start(const Chess(), 2);
    final byId = {for (final c in all) c.playerId!: c};
    final s = all[0].session!.latestState!;
    final white = byId[s['white']]!, black = byId[s['black']]!;
    white.session!.sendAction({'from': 52, 'to': 36}); // e2-e4
    await until(
      () => all
          .every((c) => (c.session!.latestState!['board'] as List)[36] == 'P'),
      what: 'e4 everywhere',
    );
    expect(black.session!.latestState!['turn'], black.playerId);
    expect(black.session!.latestState!['moves'], hasLength(20));
    black.session!.sendAction({'type': 'resign'});
    await until(() => all.every((c) => c.session!.result != null),
        what: 'result');
    expect(white.session!.result!.winners, [white.playerId]);
    expect(white.session!.result!.reason, 'resigned');
    await host.close();
  });

  test('Battleship: fleets stay private, shots are shared', () async {
    final (host, all) = await start(const Battleship(), 2);
    final byId = {for (final c in all) c.playerId!: c};
    final order =
        (all[0].session!.latestState!['players'] as List).cast<String>();
    final first = byId[order[0]]!, second = byId[order[1]]!;
    first.session!.sendAction(
        {'type': 'place', 'ships': BattleshipBoard.randomFleet(Random(1))});
    second.session!.sendAction(
        {'type': 'place', 'ships': BattleshipBoard.randomFleet(Random(2))});
    await until(
      () => all.every((c) => c.session!.latestState!['phase'] == 'battle'),
      what: 'battle starts',
    );
    // Neither view carries the other fleet.
    final mine = (first.session!.latestState!['mine'] as Map)['ships'] as List;
    expect(mine, hasLength(5));
    expect((first.session!.latestState!['theirs'] as Map)['ships'], isNull);

    first.session!.sendAction({'type': 'fire', 'cell': 0});
    await until(
      () => all.every((c) =>
          (c.session!.latestState!['last'] as Map?)?['by'] == first.playerId),
      what: 'shot everywhere',
    );
    expect(all[0].session!.latestState!['turn'], second.playerId);
    await host.close();
  });

  test('Tug of War: eight phones pull one rope', () async {
    final (host, all) = await start(const TugOfWarGame(), 8);
    await until(
      () => all.every((c) => c.session!.latestState!['phase'] == 'countdown'),
      what: 'countdown',
    );
    final teams =
        (all[0].session!.latestState!['teams'] as Map).cast<String, int>();
    expect(teams.values.where((t) => t == 0), hasLength(4));
    expect(teams.values.where((t) => t == 1), hasLength(4));
    await until(() => all[0].session!.latestState!['phase'] == 'play',
        what: 'play');
    final byId = {for (final c in all) c.playerId!: c};
    // Team 1 tap away; everyone sees the rope move their way.
    for (var i = 0; i < 6; i++) {
      for (final e in teams.entries.where((e) => e.value == 1)) {
        byId[e.key]!.session!.sendAction({'type': 'tap'});
      }
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
    await until(
      () => all.every((c) => (c.session!.latestState!['pos'] as num) > 0.05),
      what: 'rope moved to team 1',
    );
    await host.close();
  });
}
