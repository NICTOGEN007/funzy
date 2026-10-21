import 'dart:io';
import 'dart:async';

import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';
import 'package:test/test.dart';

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
  lanTransportTests();

  test('Glow Hockey over LAN: steady snapshots and quick finger response',
      () async {
    final host = RoomHost(code: 'LAN002', games: const [GlowHockey()]);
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
    hostUi.pickGame('hockey');
    guest.setReady(true);
    await until(
        () => guest.pickedGameId == 'hockey' && guest.players.last.ready);
    hostUi.startGame();
    await until(() => guest.session?.latestState != null, what: 'first state');

    var snapshots = 0;
    final sub = guest.session!.states.listen((_) => snapshots++);
    await Future<void>.delayed(const Duration(seconds: 1));
    await sub.cancel();
    expect(snapshots, inInclusiveRange(22, 38), reason: 'about 30 per second');

    // From sending a finger position to seeing the mallet there. The mallet
    // only moves at its speed limit, so ask for a short hop.
    final me = guest.playerId!;
    List<dynamic> mallet() => (guest.session!.latestState!['mallets'] as List)
        .firstWhere((m) => m['id'] == me)['p'] as List;
    final start = mallet()[0] as num;
    final watch = Stopwatch()..start();
    guest.session!.sendAction({'type': 'move', 'x': start + 0.05, 'y': 1.5});
    await until(() => ((mallet()[0] as num) - start).abs() > 0.01,
        what: 'mallet moved');
    expect(watch.elapsedMilliseconds, lessThan(250));

    await guest.leave();
    await hostUi.leave();
    await host.close();
  });

  test('full Tic-Tac-Toe game: host on loopback, guest over LAN WebSocket',
      () async {
    final host = RoomHost(code: 'LAN001', games: const [TicTacToe()]);
    final lan = LanHostTransport();
    await lan.start();
    host.addTransport(lan);

    final hostUi = host.createLocalClient('Host');
    await hostUi.connect();
    final guest = RoomClient(
        LanClientTransport(Uri.parse('ws://127.0.0.1:${lan.port}')),
        name: 'Guest');
    await guest.connect();
    await until(() => hostUi.players.length == 2 && guest.playerId != null,
        what: 'both players in lobby');

    hostUi.pickGame('tictactoe');
    guest.setReady(true);
    await until(() =>
        guest.pickedGameId == 'tictactoe' &&
        guest.players.any((p) => p.id == guest.playerId && p.ready));
    hostUi.startGame();
    await until(
        () =>
            hostUi.session?.latestState != null &&
            guest.session?.latestState != null,
        what: 'first state');

    final state = hostUi.session!.latestState!;
    final byId = {hostUi.playerId!: hostUi, guest.playerId!: guest};
    var x = byId[state['x']]!, o = byId[state['o']]!;

    // X takes the top row; O plays elsewhere.
    for (final (c, cell) in [(x, 0), (o, 3), (x, 1), (o, 4), (x, 2)]) {
      final before =
          c.session!.latestState!['board'].where((e) => e != null).length;
      c.session!.sendAction({'cell': cell});
      await until(
          () =>
              c.session!.latestState!['board'].where((e) => e != null).length >
              before,
          what: 'move $cell applied');
    }

    await until(
        () => hostUi.session?.result != null && guest.session?.result != null);
    expect(guest.session!.result!.winners, [x.playerId]);

    hostUi.returnToLobby();
    await until(() => guest.phase == 'lobby' && guest.session == null);

    await guest.leave();
    await host.close();
  });

  test('garbage frames from a LAN peer are ignored', () async {
    final host = RoomHost(code: 'LAN002', games: const [TicTacToe()]);
    final lan = LanHostTransport();
    await lan.start();
    host.addTransport(lan);
    final ui = host.createLocalClient('Host');
    await ui.connect();

    final socket = await WebSocket.connect('ws://127.0.0.1:${lan.port}');
    socket.add('not json');
    socket.add('{"t": 5}');
    socket.add('{"t":"hello","s":0,"d":{"name":"Sneaky"}}');
    await until(() => ui.players.length == 2,
        what: 'valid hello still processed');
    await socket.close();
    await host.close();
  });

  test('LAN guest loses Wi-Fi mid-game, rejoins, and finishes the match',
      () async {
    final host = RoomHost(
      code: 'LAN003',
      games: const [TicTacToe()],
      reconnectGrace: const Duration(seconds: 5),
    );
    final lan = LanHostTransport();
    await lan.start();
    host.addTransport(lan);
    final hostUi = host.createLocalClient('Host');
    await hostUi.connect();

    final uri = Uri.parse('ws://127.0.0.1:${lan.port}');
    final link = LanClientTransport(uri);
    final guest = RoomClient(
      link,
      name: 'Guest',
      reconnect: () => LanClientTransport(uri),
      reconnectDelay: const Duration(milliseconds: 20),
    );
    await guest.connect();
    await until(() => hostUi.players.length == 2 && guest.playerId != null);
    hostUi.pickGame('tictactoe');
    guest.setReady(true);
    await until(() => guest.pickedGameId == 'tictactoe');
    hostUi.startGame();
    await until(() => guest.session?.latestState != null);

    final byId = {hostUi.playerId!: hostUi, guest.playerId!: guest};
    final x = byId[guest.session!.latestState!['x']]!;
    final o = byId[guest.session!.latestState!['o']]!;
    x.session!.sendAction({'cell': 0});
    await until(() => o.session!.latestState!['turn'] == o.playerId);

    final guestId = guest.playerId;
    await link.close(); // Wi-Fi drops
    await until(() => hostUi.players.any((p) => !p.connected));
    await until(
        () =>
            !guest.reconnecting &&
            guest.playerId == guestId &&
            hostUi.players.every((p) => p.connected),
        what: 'rejoined');

    // The board survived and play continues.
    expect(guest.session!.latestState!['board'][0], x.playerId);
    for (final (c, cell) in [(o, 3), (x, 1), (o, 4), (x, 2)]) {
      c.session!.sendAction({'cell': cell});
      await until(() =>
          c.session!.latestState!['board'][cell] != null ||
          c.session!.result != null);
    }
    await until(
        () => hostUi.session?.result != null && guest.session?.result != null);
    expect(guest.session!.result!.winners, [x.playerId]);

    await guest.leave();
    await host.close();
  });
}

void lanTransportTests() {
  test('host accepts IPv4 and IPv6 clients', () async {
    final lan = LanHostTransport();
    await lan.start();
    final host = RoomHost(code: 'LAN004', games: const [TicTacToe()]);
    host.addTransport(lan);
    final ui = host.createLocalClient('Host');
    await ui.connect();

    for (final address in ['127.0.0.1', '[::1]']) {
      final client = RoomClient(
          LanClientTransport(Uri.parse('ws://$address:${lan.port}')),
          name: address);
      await client.connect();
      await until(() => client.playerId != null, what: 'join via $address');
      await client.leave();
    }
    await host.close();
  });

  test('preferred port is used, and a busy one falls back to a free port',
      () async {
    final first = LanHostTransport(port: 47999);
    await first.start();
    expect(first.port, 47999);

    final second = LanHostTransport(port: 47999);
    await second.start();
    expect(second.port, isNot(47999));
    expect(second.port, greaterThan(0));
    await first.close();
    await second.close();
  });

  test('connecting to a dead address fails fast instead of hanging', () async {
    // 192.0.2.0/24 is reserved for documentation: packets go nowhere.
    final t = LanClientTransport(Uri.parse('ws://192.0.2.1:9'),
        connectTimeout: const Duration(milliseconds: 300));
    final sw = Stopwatch()..start();
    await expectLater(t.connect(), throwsA(anything));
    expect(sw.elapsed, lessThan(const Duration(seconds: 3)));
  });
}
