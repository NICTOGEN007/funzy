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

/// A started room of [n] players: the host plus guests, all with a session.
Future<(RoomHost, List<RoomClient>)> start(
  GameDefinition game,
  int n,
) async {
  final host = RoomHost(code: 'PTY${game.id.length}$n', games: [game]);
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
  test('Connect 4: two phones play to a win', () async {
    final (host, all) = await start(const Connect4(), 2);
    final byId = {for (final c in all) c.playerId!: c};
    final s = all[0].session!.latestState!;
    final first = byId[s['first']]!, second = byId[s['second']]!;
    // first stacks column 0, second column 1; first wins on its fourth disc.
    for (var i = 0; i < 7; i++) {
      final mover = i.isEven ? first : second;
      mover.session!.sendAction({'col': i.isEven ? 0 : 1});
      await until(
        () => all.every((c) {
          final b = (c.session!.latestState!['board'] as List);
          return b.where((x) => x != null).length == i + 1;
        }),
        what: 'move $i everywhere',
      );
    }
    await until(() => all.every((c) => c.session!.result != null));
    expect(all[0].session!.result!.winners, [first.playerId]);
    await host.close();
  });

  test('Dots & Boxes: three players, lines reach everyone', () async {
    final (host, all) = await start(const DotsBoxes(), 3);
    final byId = {for (final c in all) c.playerId!: c};
    final turn = all[0].session!.latestState!['turn'] as String;
    byId[turn]!.session!.sendAction({'line': 7});
    await until(
      () => all.every(
        (c) => (c.session!.latestState!['lines'] as List)[7] == turn,
      ),
      what: 'line 7 drawn everywhere',
    );
    expect(all[2].session!.latestState!['turn'], isNot(turn));
    await host.close();
  });

  test('Memory: a mismatch flips back by itself on the host clock', () async {
    final (host, all) = await start(const MemoryMatch(), 2);
    final byId = {for (final c in all) c.playerId!: c};
    // Every card is on show for a second first; flips are refused until then.
    expect(all[0].session!.latestState!['phase'], 'preview');
    await until(
      () => all.every((c) => c.session!.latestState!['phase'] == 'play'),
      what: 'the glimpse to end',
    );
    final me = all[0].session!.latestState!['turn'] as String;
    final mover = byId[me]!;

    List<int> cards() =>
        (mover.session!.latestState!['cards'] as List).cast<int>();
    // Flip cards until two differ (the host keeps the faces secret, so keep
    // trying card pairs until a mismatch appears).
    var a = 0;
    while (true) {
      mover.session!.sendAction({'card': a});
      await until(() => cards()[a] >= 0, what: 'card $a face up');
      mover.session!.sendAction({'card': a + 1});
      await until(
        () =>
            cards()[a + 1] >= 0 &&
            (mover.session!.latestState!['up'] as List).length +
                    (mover.session!.latestState!['matched'] as List)
                        .where((m) => m == true)
                        .length >=
                2,
        what: 'second card',
      );
      if (mover.session!.latestState!['peeking'] == true) break;
      a += 2; // it matched; they keep the turn, so try the next pair
    }
    // Both faces are visible to the other player too, then they hide.
    final other = all.firstWhere((c) => c.playerId != me);
    expect(
      (other.session!.latestState!['cards'] as List).where((c) => c >= 0),
      isNotEmpty,
    );
    await until(
      () => mover.session!.latestState!['peeking'] == false,
      what: 'cards hide again',
    );
    expect(mover.session!.latestState!['turn'], isNot(me));
    expect(
      (mover.session!.latestState!['cards'] as List)
          .cast<int>()
          .where((c) => c >= 0)
          .length,
      a, // only earlier matched pairs remain face up
    );
    await host.close();
  });

  test('Ludo: four players take a turn each and all see the same board',
      () async {
    final (host, all) = await start(const Ludo(), 4);
    final byId = {for (final c in all) c.playerId!: c};
    final first = all[0].session!.latestState!['turn'] as String;
    byId[first]!.session!.sendAction({'type': 'roll'});
    await until(
      () => all.every((c) => (c.session!.latestState!['seq'] as int) >= 1),
      what: 'roll seen by all',
    );
    final seen = {for (final c in all) c.session!.latestState!['last']};
    expect(seen, hasLength(1));
    expect((seen.first as Map)['die'], inInclusiveRange(1, 6));
    expect(all[0].session!.latestState!['order'], hasLength(4));
    await host.close();
  });
}
