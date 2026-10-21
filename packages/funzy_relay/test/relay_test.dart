import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';
import 'package:funzy_relay/relay_server.dart';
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

Future<RelayServer> startRelay(
    [RelayLimits limits = const RelayLimits()]) async {
  final server = RelayServer(limits: limits);
  await server.start(address: InternetAddress.loopbackIPv4);
  return server;
}

Uri urlOf(RelayServer s) => Uri.parse('ws://127.0.0.1:${s.port}');

/// A room hosted through the relay, with the host's own UI on loopback.
Future<(RoomHost, RoomClient, RelayHostTransport)> hostRoom(
  RelayServer relay,
  String code, {
  List<GameDefinition> games = const [TicTacToe()],
  Duration grace = const Duration(seconds: 5),
}) async {
  final host = RoomHost(code: code, games: games, reconnectGrace: grace);
  final transport = RelayHostTransport(urlOf(relay), code);
  await transport.start();
  host.addTransport(transport);
  final ui = host.createLocalClient('Host');
  await ui.connect();
  return (host, ui, transport);
}

Future<RoomClient> joinRoom(RelayServer relay, String code, String name) async {
  final uri = urlOf(relay);
  final guest = RoomClient(
    RelayClientTransport(uri, code),
    name: name,
    reconnect: () => RelayClientTransport(uri, code),
    reconnectDelay: const Duration(milliseconds: 20),
  );
  await guest.connect();
  await until(() => guest.playerId != null, what: '$name welcomed');
  return guest;
}

Future<RelayException> refusal(Future<void> attempt) async {
  try {
    await attempt;
  } on RelayException catch (e) {
    return e;
  }
  fail('expected the relay to refuse');
}

void main() {
  late RelayServer relay;
  tearDown(() => relay.close());

  test('a full Tic-Tac-Toe game, host on loopback and guest over the relay',
      () async {
    relay = await startRelay();
    final (host, hostUi, _) = await hostRoom(relay, 'ABC234');
    final guest = await joinRoom(relay, 'abc234', 'Guest'); // case-insensitive
    expect(guest.code, 'ABC234');

    hostUi.pickGame('tictactoe');
    guest.setReady(true);
    await until(() =>
        guest.pickedGameId == 'tictactoe' &&
        guest.players.any((p) => p.id == guest.playerId && p.ready));
    hostUi.startGame();
    await until(() =>
        hostUi.session?.latestState != null &&
        guest.session?.latestState != null);

    final state = hostUi.session!.latestState!;
    final byId = {hostUi.playerId!: hostUi, guest.playerId!: guest};
    final x = byId[state['x']]!, o = byId[state['o']]!;
    for (final (c, cell) in [(x, 0), (o, 3), (x, 1), (o, 4), (x, 2)]) {
      final before =
          c.session!.latestState!['board'].where((e) => e != null).length;
      c.session!.sendAction({'cell': cell});
      await until(() =>
          c.session!.latestState!['board'].where((e) => e != null).length >
          before);
    }
    await until(
        () => hostUi.session?.result != null && guest.session?.result != null);
    expect(guest.session!.result!.winners, [x.playerId]);

    // Rematch works through the relay too.
    hostUi.rematch();
    await until(() => guest.session?.result == null && guest.session != null);

    await guest.leave();
    await host.close();
  });

  test('a guest who drops mid-game rejoins by token and finishes', () async {
    relay = await startRelay();
    final (host, hostUi, _) = await hostRoom(relay, 'DROP22');
    final uri = urlOf(relay);
    final link = RelayClientTransport(uri, 'DROP22');
    final guest = RoomClient(
      link,
      name: 'Guest',
      reconnect: () => RelayClientTransport(uri, 'DROP22'),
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
    await link.close(); // mobile data blips
    await until(() => hostUi.players.any((p) => !p.connected));
    await until(() =>
        !guest.reconnecting &&
        guest.playerId == guestId &&
        hostUi.players.every((p) => p.connected));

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

  test('Glow Hockey snapshots reach a guest about 30 times a second', () async {
    relay = await startRelay();
    final (host, hostUi, _) =
        await hostRoom(relay, 'HOCK22', games: const [GlowHockey()]);
    final guest = await joinRoom(relay, 'HOCK22', 'Guest');
    hostUi.pickGame('hockey');
    guest.setReady(true);
    await until(
        () => guest.pickedGameId == 'hockey' && guest.players.last.ready);
    hostUi.startGame();
    await until(() => guest.session?.latestState != null);

    var snapshots = 0;
    final sub = guest.session!.states.listen((_) => snapshots++);
    await Future<void>.delayed(const Duration(seconds: 1));
    await sub.cancel();
    expect(snapshots, inInclusiveRange(22, 38));

    await guest.leave();
    await host.close();
  });

  group('refusals', () {
    test('an unknown code fails fast with notFound', () async {
      relay = await startRelay();
      final e =
          await refusal(RelayClientTransport(urlOf(relay), 'NOPE22').connect());
      expect(e.notFound, isTrue);
    });

    test('a code that is already hosted is refused', () async {
      relay = await startRelay();
      final (host, _, _) = await hostRoom(relay, 'TAKEN2');
      final e =
          await refusal(RelayHostTransport(urlOf(relay), 'TAKEN2').start());
      expect(e.conflict, isTrue);
      expect(relay.roomCount, 1);
      await host.close();
    });

    test('a badly formed code is refused', () async {
      relay = await startRelay();
      final e =
          await refusal(RelayHostTransport(urlOf(relay), 'no way!').start());
      expect(e.conflict, isTrue);
    });

    test('a full room turns guests away', () async {
      relay = await startRelay(const RelayLimits(maxGuestsPerRoom: 2));
      final (host, _, _) = await hostRoom(relay, 'FULL22');
      final a = await joinRoom(relay, 'FULL22', 'A');
      final b = await joinRoom(relay, 'FULL22', 'B');
      final e =
          await refusal(RelayClientTransport(urlOf(relay), 'FULL22').connect());
      expect(e.conflict, isTrue);
      await a.leave();
      await b.leave();
      await host.close();
    });

    test('guessing codes gets an address rate limited', () async {
      relay = await startRelay(const RelayLimits(failedLookupsPerMinute: 3));
      for (var i = 0; i < 3; i++) {
        final e = await refusal(
            RelayClientTransport(urlOf(relay), 'AAAA2$i').connect());
        expect(e.notFound, isTrue);
      }
      final e =
          await refusal(RelayClientTransport(urlOf(relay), 'AAAA29').connect());
      expect(e.rateLimited, isTrue);
    });

    test('one address can only hold so many rooms', () async {
      relay = await startRelay(const RelayLimits(maxRoomsPerIp: 1));
      final (host, _, _) = await hostRoom(relay, 'ROOM22');
      final e =
          await refusal(RelayHostTransport(urlOf(relay), 'ROOM23').start());
      expect(e.rateLimited, isTrue);
      await host.close();
    });
  });

  group('lifecycle', () {
    test('the host leaving closes the room and its guests', () async {
      relay = await startRelay();
      final (host, _, _) = await hostRoom(relay, 'GONE22');
      final guest = await joinRoom(relay, 'GONE22', 'Guest');
      await host.close();
      await until(() => guest.closedReason != null, what: 'guest told');
      expect(relay.roomCount, 0);
      // The code is free again.
      final again = RelayHostTransport(urlOf(relay), 'GONE22');
      await again.start();
      await again.close();
    });

    test('losing the relay is reported to the host', () async {
      relay = await startRelay();
      final (host, _, transport) = await hostRoom(relay, 'LOST22');
      var lost = false;
      unawaited(transport.lost.then((_) => lost = true));
      await relay.close();
      await until(() => lost, what: 'host told the relay is gone');
      await host.close();
    });

    test('closing the room on purpose is not reported as lost', () async {
      relay = await startRelay();
      final (host, _, transport) = await hostRoom(relay, 'DONE22');
      var lost = false;
      unawaited(transport.lost.then((_) => lost = true));
      await host.close();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(lost, isFalse);
    });

    test('a guest who never says hello is dropped', () async {
      relay = await startRelay(
          const RelayLimits(handshakeTimeout: Duration(milliseconds: 100)));
      final (host, hostUi, _) = await hostRoom(relay, 'SLOW22');
      final silent = RelayClientTransport(urlOf(relay), 'SLOW22');
      await silent.connect();
      // Never sends hello; the relay hangs up and the stream ends.
      await silent.messages.toList().timeout(const Duration(seconds: 2));
      expect(hostUi.players.length, 1);
      await host.close();
    });
  });

  group('abuse', () {
    test('garbage and oversize frames do not disturb the room', () async {
      relay = await startRelay(const RelayLimits(maxGuestFrameBytes: 1024));
      final (host, hostUi, _) = await hostRoom(relay, 'JUNK22');
      final good = await joinRoom(relay, 'JUNK22', 'Good');

      final bad = await WebSocket.connect(
          'ws://127.0.0.1:${relay.port}/join?code=JUNK22');
      bad.listen((_) {}); // so the close frame is read
      bad.add('not json');
      bad.add('{"t": 5}');
      bad.add([1, 2, 3]); // binary
      bad.add('{"t":"hello","s":0,"d":{"name":"Sneaky"}}');
      await until(() => hostUi.players.length == 3,
          what: 'valid hello after junk');

      bad.add('x' * 2000);
      await bad.done.timeout(const Duration(seconds: 2));
      expect(bad.closeCode, RelayClose.tooBig);
      await until(() => hostUi.players.length == 2, what: 'sneaky left');
      expect(good.playerId, isNotNull);
      await good.leave();
      await host.close();
    });

    test('a guest flooding frames is cut off', () async {
      relay = await startRelay(const RelayLimits(guestFramesPerSecond: 20));
      final (host, _, _) = await hostRoom(relay, 'FLOOD2');
      final bad = await WebSocket.connect(
          'ws://127.0.0.1:${relay.port}/join?code=FLOOD2');
      bad.listen((_) {}); // so the close frame is read
      for (var i = 0; i < 100; i++) {
        bad.add('{"t":"ping","s":$i,"d":{}}');
      }
      await bad.done.timeout(const Duration(seconds: 2));
      expect(bad.closeCode, RelayClose.rateLimited);
      await host.close();
    });

    test('/info tells the app the server name and how many rooms are open',
        () async {
      relay = RelayServer(name: '  Fahad\'s   server  ');
      await relay.start(address: InternetAddress.loopbackIPv4);
      Future<Map<String, dynamic>> info() async {
        final client = HttpClient();
        final res = await (await client
                .getUrl(Uri.parse('http://127.0.0.1:${relay.port}/info')))
            .close();
        final body = await res.transform(utf8.decoder).join();
        client.close();
        return jsonDecode(body) as Map<String, dynamic>;
      }

      expect(await info(), {'funzy': 1, 'name': "Fahad's server", 'rooms': 0});
      final (host, _, _) = await hostRoom(relay, 'INFO22');
      expect((await info())['rooms'], 1);
      await host.close();
    });

    test('server names are tidied and never empty', () {
      expect(cleanServerName(''), defaultServerName);
      expect(cleanServerName('   '), defaultServerName);
      expect(cleanServerName('a\nb'), 'a b');
      expect(cleanServerName('x' * 50).length, 32);
    });

    test('plain HTTP gets a 404 and /health answers', () async {
      relay = await startRelay();
      final client = HttpClient();
      final health = await (await client
              .getUrl(Uri.parse('http://127.0.0.1:${relay.port}/health')))
          .close();
      expect(health.statusCode, 200);
      final other = await (await client.getUrl(
              Uri.parse('http://127.0.0.1:${relay.port}/join?code=ABC234')))
          .close();
      expect(other.statusCode, 404);
      client.close();
    });
  });
}
