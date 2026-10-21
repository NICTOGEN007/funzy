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

void main() {
  test('eight players play Snakes & Ladders; a ninth is refused', () async {
    final host = RoomHost(code: 'SNK888', games: const [SnakesLadders()]);
    final remote = LoopbackHostTransport();
    host.addTransport(remote);
    final hostUi = host.createLocalClient('Host');
    await hostUi.connect();

    final guests = <RoomClient>[];
    for (var i = 1; i < 8; i++) {
      final c = RoomClient(remote.createClient(), name: 'G$i');
      await c.connect();
      guests.add(c);
    }
    await until(() => hostUi.players.length == 8, what: 'eight in the room');

    final ninth = RoomClient(remote.createClient(), name: 'Late');
    await ninth.connect();
    await until(() => ninth.lastError?['code'] == 'room_full');
    expect(hostUi.players.length, 8);

    hostUi.pickGame('snakesladders');
    for (final g in guests) {
      g.setReady(true);
    }
    await until(() => hostUi.players.every((p) => p.isHost || p.ready));
    hostUi.startGame();
    final all = [hostUi, ...guests];
    await until(() => all.every((c) => c.session?.latestState != null),
        what: 'game started for everyone');

    final byId = {for (final c in all) c.playerId!: c};
    final order =
        (hostUi.session!.latestState!['order'] as List).cast<String>();
    expect(order.toSet(), byId.keys.toSet());

    // Everyone takes a turn in order; each sees the same positions.
    for (var i = 0; i < 8; i++) {
      final mover = byId[order[i]]!;
      final before = hostUi.session!.latestState!['moves'] as int;
      mover.session!.sendAction({'roll': true});
      await until(() => all.every(
          (c) => (c.session!.latestState!['moves'] as int) == before + 1));
      final last = hostUi.session!.latestState!['lastMove'] as Map;
      expect(last['player'], order[i]);
      expect(last['die'], inInclusiveRange(1, 6));
    }
    final positions = Map.of(hostUi.session!.latestState!['positions'] as Map);
    for (final c in all) {
      expect(c.session!.latestState!['positions'], positions);
    }
    expect(hostUi.session!.latestState!['turn'], order[0]);

    // Rolling out of turn is refused and changes nothing.
    final notMe = byId[order[1]]!;
    notMe.session!.sendAction({'roll': true});
    await until(() => notMe.lastError?['code'] == 'invalid_action');
    expect(hostUi.session!.latestState!['moves'], 8);

    await host.close();
  });
}
