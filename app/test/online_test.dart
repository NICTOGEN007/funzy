import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funzy/audio/sfx.dart';
import 'package:funzy/lobby/home_screen.dart';
import 'package:funzy/lobby/name_store.dart';
import 'package:funzy/lobby/online_screen.dart';
import 'package:funzy/lobby/room_controller.dart';
import 'package:funzy/lobby/room_screen.dart';
import 'package:funzy/net/relay_config.dart';
import 'package:funzy/ui/theme.dart';
import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_relay/relay_server.dart';

void main() {
  setUpAll(() {
    SfxService.instance.enabled = false;
    HttpOverrides.global =
        null; // flutter_test fakes HTTP; probeRelay needs the real thing
  });

  test('only wss, or ws on a local network, is accepted as a relay', () {
    expect(parseRelayUri(''), isNull);
    expect(parseRelayUri('wss://relay.example.com'), isNotNull);
    expect(parseRelayUri('ws://relay.example.com'), isNull);
    expect(parseRelayUri('http://relay.example.com'), isNull);
    expect(parseRelayUri('ws://127.0.0.1:8080'), isNotNull);
    expect(parseRelayUri('ws://192.168.1.20:8080'), isNotNull);
    expect(parseRelayUri('ws://172.20.0.5'), isNotNull);
    expect(parseRelayUri('ws://172.40.0.5'), isNull);
    expect(parseRelayUri('ws://8.8.8.8'), isNull);
    expect(parseRelayUri('ws://localhost:9'), isNotNull);
  });

  test('typed addresses get a sensible scheme', () {
    expect(
      normalizeRelayAddress('relay.example.com').toString(),
      'wss://relay.example.com',
    );
    expect(
      normalizeRelayAddress(' relay.example.com:8443/ ').toString(),
      'wss://relay.example.com:8443',
    );
    expect(
      normalizeRelayAddress('192.168.1.5:8080').toString(),
      'ws://192.168.1.5:8080',
    );
    expect(
      normalizeRelayAddress('wss://x.io/path?a=1').toString(),
      'wss://x.io',
    );
    expect(normalizeRelayAddress('ws://8.8.8.8'), isNull);
    expect(normalizeRelayAddress('http://x.io'), isNull);
    expect(normalizeRelayAddress('  '), isNull);
  });

  test('online errors read clearly', () {
    expect(
      onlineErrorMessage(const RelayException(RelayClose.notFound)),
      contains('No room'),
    );
    expect(
      onlineErrorMessage(const RelayException(RelayClose.conflict)),
      contains('full'),
    );
    expect(
      onlineErrorMessage(const RelayException(RelayClose.rateLimited)),
      contains('Too many'),
    );
    expect(
      onlineErrorMessage(const SocketException('x')),
      contains('online server'),
    );
  });

  test(
    'host and guest meet through a relay and the host sees them join',
    () async {
      final relay = RelayServer();
      await relay.start(address: InternetAddress.loopbackIPv4);
      final server = Uri.parse('ws://127.0.0.1:${relay.port}');

      final host = await RoomController.hostingOnline(
        name: 'Hosty',
        server: server,
      );
      Future<void> until(bool Function() cond) async {
        final end = DateTime.now().add(const Duration(seconds: 3));
        while (!cond() && DateTime.now().isBefore(end)) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      }

      await until(() => host.client.code != null);
      final code = host.client.code!;
      expect(host.relay, isNotNull);
      final guest = await RoomController.joinOnline(
        name: 'Guesty',
        server: server,
        code: code,
      );

      final end = DateTime.now().add(const Duration(seconds: 3));
      while (host.client.players.length < 2 && DateTime.now().isBefore(end)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(
        host.client.players.map((p) => p.name),
        containsAll(['Hosty', 'Guesty']),
      );

      await expectLater(
        RoomController.joinOnline(name: 'X', server: server, code: 'ZZZZ99'),
        throwsA(
          isA<RelayException>().having((e) => e.notFound, 'notFound', true),
        ),
      );

      guest.dispose();
      host.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await relay.close();
    },
  );

  Future<void> pumpOnline(
    WidgetTester tester, {
    List<Uri> builtIn = const [],
    ServerStore? store,
    required RelayProbe probe,
  }) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: funzyTheme(),
        home: OnlineScreen(
          playerName: 'Tester',
          builtIn: builtIn,
          store: store ?? MemoryServerStore(),
          probe: probe,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  RelayServerInfo up(Uri uri, String name, {int rooms = 0}) => RelayServerInfo(
    uri: uri,
    name: name,
    rooms: rooms,
    latency: const Duration(milliseconds: 42),
  );

  final alpha = Uri.parse('wss://alpha.example.com');
  final beta = Uri.parse('wss://beta.example.com');

  testWidgets('no server answering means no way to play online', (
    tester,
  ) async {
    await pumpOnline(tester, builtIn: [alpha], probe: (_) async => null);
    expect(find.textContaining("No servers available"), findsOneWidget);
    expect(find.text('Unavailable server'), findsOneWidget);
    expect(find.text('Create private room'), findsNothing);
    expect(find.byKey(const Key('onlineJoin')), findsNothing);
  });

  testWidgets('no servers at all says the same', (tester) async {
    await pumpOnline(tester, probe: (_) async => null);
    expect(find.textContaining("No servers available"), findsOneWidget);
    expect(find.text('Create private room'), findsNothing);
  });

  testWidgets('servers that answer are listed by name and can be picked', (
    tester,
  ) async {
    await pumpOnline(
      tester,
      builtIn: [alpha, beta],
      probe: (u) async => u == alpha
          ? up(u, "Fahad's server", rooms: 2)
          : up(u, 'Weekend games'),
    );
    expect(find.text("Fahad's server"), findsOneWidget);
    expect(find.text('Weekend games'), findsOneWidget);
    expect(find.textContaining('2 rooms'), findsOneWidget);
    expect(find.textContaining('42 ms'), findsWidgets);
    expect(find.text("Play on Fahad's server"), findsOneWidget);

    await tester.tap(find.text('Weekend games'));
    await tester.pump();
    expect(find.text("Play on Weekend games"), findsOneWidget);

    await tester.enterText(find.byKey(const Key('onlineCode')), 'AB');
    await tester.tap(find.byKey(const Key('onlineJoin')));
    await tester.pump();
    expect(find.text('Enter the 6-character room code'), findsOneWidget);
  });

  testWidgets('an offline server is listed but cannot be played on', (
    tester,
  ) async {
    await pumpOnline(
      tester,
      builtIn: [alpha, beta],
      probe: (u) async => u == alpha ? up(u, 'Alpha') : null,
    );
    expect(find.textContaining('Offline'), findsOneWidget);
    expect(find.text("Play on Alpha"), findsOneWidget);
    await tester.tap(find.byKey(Key('server-$beta')));
    await tester.pump();
    expect(find.text("Play on Alpha"), findsOneWidget); // still alpha
  });

  testWidgets('a server the player adds is saved and can be removed', (
    tester,
  ) async {
    final store = MemoryServerStore();
    await pumpOnline(
      tester,
      store: store,
      probe: (u) async =>
          u.host == 'friend.example.com' ? up(u, 'Friend box') : null,
    );
    expect(find.textContaining("No servers available"), findsOneWidget);

    await tester.tap(find.byKey(const Key('addServer')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('serverAddress')),
      'friend.example.com',
    );
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(find.text('Friend box'), findsOneWidget);
    expect(find.text("Play on Friend box"), findsOneWidget);
    expect((await store.load()).map((u) => u.toString()), [
      'wss://friend.example.com',
    ]);

    await tester.tap(find.byTooltip('Remove server'));
    await tester.pumpAndSettle();
    expect(find.text('Friend box'), findsNothing);
    expect(await store.load(), isEmpty);
    expect(find.textContaining("No servers available"), findsOneWidget);
  });

  testWidgets('a bad address is refused', (tester) async {
    await pumpOnline(tester, probe: (_) async => null);
    await tester.tap(find.byKey(const Key('addServer')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('serverAddress')),
      'ws://8.8.8.8',
    );
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.textContaining("isn't a valid server address"), findsOneWidget);
  });

  testWidgets('the home screen leads to the online screen', (tester) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: funzyTheme(), home: const HomeScreen()),
    );
    await tester.pump();
    expect(find.byKey(const Key('playOnline')), findsOneWidget);
  });

  group('the home screen join code', () {
    // The home screen is left standing at the end of each test: taking it
    // down stops the Wi-Fi scanner, whose plugin doesn't exist in tests.
    Future<void> pumpHome(WidgetTester tester, List<Uri> relays) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: funzyTheme(),
          home: HomeScreen(nameStore: MemoryNameStore(), relays: relays),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    Future<void> join(WidgetTester tester, String code) async {
      await tester.enterText(find.byType(TextField).at(1), code);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Join'));
      await tester.pump();
      // The connection takes several real network round trips; each one
      // needs real time, then a pump to let the app carry on from it.
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump(const Duration(milliseconds: 600));
    }

    testWidgets('a code no nearby room has is tried on the default server', (
      tester,
    ) async {
      late RelayServer relay;
      late RoomController host;
      late Uri server;
      await tester.runAsync(() async {
        relay = RelayServer();
        await relay.start(address: InternetAddress.loopbackIPv4);
        server = Uri.parse('ws://127.0.0.1:${relay.port}');
        host = await RoomController.hostingOnline(
          name: 'Hosty',
          server: server,
        );
        final end = DateTime.now().add(const Duration(seconds: 3));
        while (host.client.code == null && DateTime.now().isBefore(end)) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
      await pumpHome(tester, [server]);
      await join(tester, host.client.code!.toLowerCase());

      expect(find.byType(RoomScreen), findsOneWidget);
      final guest = tester.widget<RoomScreen>(find.byType(RoomScreen));
      expect(guest.controller.client.code, host.client.code);
      expect(
        host.client.players.map((p) => p.name),
        containsAll(['Hosty', 'Player']),
      );

      await tester.runAsync(() async {
        host.dispose();
        await Future<void>.delayed(const Duration(milliseconds: 150));
        await relay.close();
      });
    });

    testWidgets('a code the server does not have says so', (tester) async {
      late RelayServer relay;
      late Uri server;
      await tester.runAsync(() async {
        relay = RelayServer();
        await relay.start(address: InternetAddress.loopbackIPv4);
        server = Uri.parse('ws://127.0.0.1:${relay.port}');
      });
      await pumpHome(tester, [server]);
      await join(tester, 'ZZZZ99');
      expect(find.textContaining('No room with that code'), findsOneWidget);
      expect(find.byType(RoomScreen), findsNothing);
      await tester.runAsync(relay.close);
    });

    testWidgets('a code of the wrong length is refused', (tester) async {
      await pumpHome(tester, [Uri.parse('wss://alpha.example.com')]);
      await join(tester, 'AB');
      expect(find.text('Enter the 6-character room code'), findsOneWidget);
    });

    testWidgets('with no online server it only looks nearby', (tester) async {
      await pumpHome(tester, const []);
      await join(tester, 'ZZZZ99');
      expect(find.text('No nearby room with that code'), findsOneWidget);
    });
  });

  test(
    'probeRelay reads a real relay, and returns null for anything else',
    () async {
      final relay = RelayServer(name: 'Probe me');
      await relay.start(address: InternetAddress.loopbackIPv4);
      final relayUrl = Uri.parse('ws://127.0.0.1:${relay.port}');
      final found = await probeRelay(relayUrl);
      expect(found?.name, 'Probe me');
      expect(found?.rooms, 0);

      // A web server that isn't Funzy, and a port nobody is listening on.
      final other = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      other.listen(
        (r) => r.response
          ..write('hello')
          ..close(),
      );
      expect(
        await probeRelay(Uri.parse('ws://127.0.0.1:${other.port}')),
        isNull,
      );
      await other.close(force: true);
      await relay.close();
      expect(await probeRelay(relayUrl), isNull);
    },
  );
}
