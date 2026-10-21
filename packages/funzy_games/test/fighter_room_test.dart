import 'dart:async';

import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';
import 'package:test/test.dart';

Future<void> until(bool Function() cond,
    {String? what, int seconds = 5}) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  while (!cond()) {
    if (DateTime.now().isAfter(end)) {
      fail('timed out waiting for ${what ?? 'condition'}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  test('a fight over a real LAN socket: input moves you, a punch lands',
      () async {
    final host = RoomHost(code: 'FIGHT1', games: const [Fighters()]);
    final lan = LanHostTransport();
    await lan.start();
    host.addTransport(lan);
    final hostUi = host.createLocalClient('Host');
    await hostUi.connect();
    final guest = RoomClient(
        LanClientTransport(Uri.parse('ws://127.0.0.1:${lan.port}')),
        name: 'Guest');
    await guest.connect();
    await until(() => guest.playerId != null);

    hostUi.pickGame('fighters');
    hostUi.setOptions({'roundsToWin': 1});
    guest.setReady(true);
    await until(
        () => guest.pickedGameId == 'fighters' && guest.players.last.ready);
    await until(() => guest.options['roundsToWin'] == 1);
    hostUi.startGame();
    await until(() => guest.session?.latestState != null, what: 'first state');

    Map<String, dynamic> state() => guest.session!.latestState!;
    Map<String, dynamic> me() =>
        (state()['fighters'] as List)[state()['me'] as int]
            as Map<String, dynamic>;
    Map<String, dynamic> them() =>
        (state()['fighters'] as List)[1 - (state()['me'] as int)]
            as Map<String, dynamic>;

    // Both choose a fighter on the select screen and lock in.
    expect(state()['phase'], 'select');
    guest.session!.sendAction({'type': 'pick', 'fighter': 'brute'});
    guest.session!.sendAction({'type': 'lock'});
    hostUi.session!.sendAction({'type': 'lock'});
    await until(() => state()['phase'] == 'intro', what: 'match begins');
    expect(me()['st'], fighterStyleIndex('brute'));
    expect(me()['mh'], 120);

    // Steady snapshots during the intro.
    var snapshots = 0;
    final sub = guest.session!.states.listen((_) => snapshots++);
    await until(() => state()['phase'] == 'fight',
        what: 'fight starts', seconds: 5);
    await sub.cancel();
    expect(snapshots, greaterThan(40), reason: 'about 30 a second for 2 s');

    // Walk towards the opponent.
    final x0 = me()['x'] as num;
    final dir = (them()['x'] as num) > x0 ? 'r' : 'l';
    guest.session!.sendAction({
      'type': 'input',
      'l': dir == 'l',
      'r': dir == 'r',
      'd': false,
      'b': false,
    });
    await until(() => ((me()['x'] as num) - (them()['x'] as num)).abs() < 0.45,
        what: 'walked up to the opponent');
    guest.session!.sendAction(
        {'type': 'input', 'l': false, 'r': false, 'd': false, 'b': false});

    // Close in and keep jabbing until it connects.
    for (var i = 0; i < 40 && (them()['hp'] as num) == 100; i++) {
      guest.session!.sendAction({'type': 'press', 'btn': 'punch'});
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    expect(them()['hp'], lessThan(100));

    await guest.leave();
    await until(() => hostUi.session?.result != null);
    expect(hostUi.session!.result!.winners, [hostUi.playerId]);
    await hostUi.leave();
    await host.close();
  });
}
