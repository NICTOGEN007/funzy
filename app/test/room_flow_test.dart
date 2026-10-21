import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funzy/audio/sfx.dart';
import 'package:funzy/games/registry.dart';
import 'package:funzy/lobby/room_controller.dart';
import 'package:funzy/lobby/room_screen.dart';
import 'package:funzy/net/lan_discovery.dart';
import 'package:funzy/ui/theme.dart';
import 'package:funzy_core/funzy_core.dart';

void main() {
  setUpAll(() => SfxService.instance.enabled = false);

  test('room codes are 6 chars from the unambiguous alphabet', () {
    for (var i = 0; i < 200; i++) {
      expect(generateRoomCode(), matches(RegExp(r'^[A-HJ-NP-Z2-9]{6}$')));
    }
  });

  test(
    'room addresses: announced IPv4 first, IPv6-only resolution still works',
    () {
      // What Avahi gave us when hosting from the Linux desktop: IPv6 only.
      expect(LanScanner.candidateHosts('192.168.1.4', ['2401:4900::fabe']), [
        '192.168.1.4',
        '2401:4900::fabe',
      ]);
      expect(
        LanScanner.candidateHosts(null, [
          'fe80::1',
          '192.168.1.23',
          '192.168.1.23',
        ]),
        ['192.168.1.23', 'fe80::1'],
      );
      expect(LanScanner.candidateHosts('', const []), isEmpty);
    },
  );

  test('every registered game has a unique id', () {
    final ids = games.map((g) => g.definition.id).toList();
    expect(ids.toSet().length, ids.length);
  });

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
  }

  testWidgets('host lobby: start is gated until a game is picked and a '
      'second player is ready', (tester) async {
    final host = RoomHost(
      code: 'TEST42',
      games: [for (final g in games) g.definition],
    );
    final remote = LoopbackHostTransport();
    host.addTransport(remote);
    final client = host.createLocalClient('Hosty');
    await tester.runAsync(() => client.connect());
    final controller = RoomController(client);

    await tester.pumpWidget(
      MaterialApp(
        theme: funzyTheme(),
        home: RoomScreen(controller: controller),
      ),
    );
    await settle(tester);

    expect(find.text('TEST42'), findsOneWidget);
    expect(find.text('Hosty (you)'), findsOneWidget);
    expect(find.text('Pick a game to start'), findsOneWidget);
    final start = find.widgetWithText(FilledButton, 'Start game');
    expect(tester.widget<FilledButton>(start).onPressed, isNull);

    await tester.pump(const Duration(seconds: 1)); // cards finish popping in
    await tester.tap(find.text('TIC-TAC-TOE'));
    await settle(tester);
    expect(find.text('Waiting for players (1/2)'), findsOneWidget);

    final guest = RoomClient(remote.createClient(), name: 'Gus');
    await tester.runAsync(() => guest.connect());
    await settle(tester);
    expect(find.text('Waiting for 1 player to get ready'), findsOneWidget);

    guest.setReady(true);
    await settle(tester);
    expect(tester.widget<FilledButton>(start).onPressed, isNotNull);

    await tester.runAsync(() async {
      await guest.leave();
      await client.leave();
      await host.close();
    });
  });

  testWidgets('full game on screen: play to a win, host rematches', (
    tester,
  ) async {
    final host = RoomHost(
      code: 'PLAY99',
      games: [for (final g in games) g.definition],
    );
    final remote = LoopbackHostTransport();
    host.addTransport(remote);
    final hostClient = host.createLocalClient('Hosty');
    final guest = RoomClient(remote.createClient(), name: 'Gus');
    await tester.runAsync(() async {
      await hostClient.connect();
      await guest.connect();
    });
    final controller = RoomController(hostClient);
    await tester.pumpWidget(
      MaterialApp(
        theme: funzyTheme(),
        home: RoomScreen(controller: controller),
      ),
    );
    await settle(tester);

    hostClient.pickGame('tictactoe');
    guest.setReady(true);
    await settle(tester);
    hostClient.startGame();
    await settle(tester);
    await settle(tester);

    expect(find.text('Tic-Tac-Toe'), findsOneWidget); // app bar title
    final state = hostClient.session!.latestState!;
    final xIsHost = state['x'] == hostClient.playerId;
    final (xc, oc) = xIsHost ? (hostClient, guest) : (guest, hostClient);

    // X wins the top row.
    for (final (c, cell) in [(xc, 0), (oc, 3), (xc, 1), (oc, 4), (xc, 2)]) {
      c.session!.sendAction({'cell': cell});
      await settle(tester);
    }
    await settle(tester);

    expect(find.text('Rematch'), findsOneWidget);
    expect(find.text(xIsHost ? 'You won!' : 'Gus won'), findsOneWidget);
    expect(controller.scores[state['x']], 1);

    await tester.pumpAndSettle();
    expect(find.byType(TweenAnimationBuilder<double>), findsWidgets);
    await tester.tap(find.text('Rematch'));
    await settle(tester);
    await settle(tester);
    expect(find.text('Rematch'), findsNothing);
    // Placed marks are the only TweenAnimationBuilders on the board: the
    // finished game's X's and O's must be gone.
    expect(
      find.byType(TweenAnimationBuilder<double>),
      findsNothing,
      reason: 'rematch must start from an empty board',
    );
    expect(hostClient.session!.result, isNull);
    expect(controller.scores[state['x']], 1, reason: 'score survives rematch');

    await tester.runAsync(() async {
      await guest.leave();
      await hostClient.leave();
      await host.close();
    });
  });

  testWidgets('host sees a banner while a player is reconnecting', (
    tester,
  ) async {
    final host = RoomHost(
      code: 'BLIP11',
      games: [for (final g in games) g.definition],
      reconnectGrace: const Duration(seconds: 30),
    );
    final remote = LoopbackHostTransport();
    host.addTransport(remote);
    final hostClient = host.createLocalClient('Hosty');
    final link = remote.createClient();
    final guest = RoomClient(link, name: 'Gus');
    await tester.runAsync(() async {
      await hostClient.connect();
      await guest.connect();
    });
    final controller = RoomController(hostClient);
    await tester.pumpWidget(
      MaterialApp(
        theme: funzyTheme(),
        home: RoomScreen(controller: controller),
      ),
    );
    await settle(tester);
    hostClient.pickGame('tictactoe');
    guest.setReady(true);
    await settle(tester);
    hostClient.startGame();
    await settle(tester);
    await settle(tester);
    expect(find.textContaining('lost connection'), findsNothing);

    await tester.runAsync(() => link.close());
    await settle(tester);
    // The spinner animates forever, so advance time instead of settling.
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Gus lost connection'), findsOneWidget);

    await tester.runAsync(() async {
      await hostClient.leave();
      await host.close();
    });
  });

  testWidgets('tiny tiled window: board stays big enough to tap', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(309, 327);
    addTearDown(tester.view.reset);

    final host = RoomHost(
      code: 'TINY01',
      games: [for (final g in games) g.definition],
    );
    final remote = LoopbackHostTransport();
    host.addTransport(remote);
    final hostClient = host.createLocalClient('Hosty');
    final guest = RoomClient(remote.createClient(), name: 'Gus');
    await tester.runAsync(() async {
      await hostClient.connect();
      await guest.connect();
    });
    final controller = RoomController(hostClient);
    await tester.pumpWidget(
      MaterialApp(
        theme: funzyTheme(),
        home: RoomScreen(controller: controller),
      ),
    );
    await settle(tester);
    hostClient.pickGame('tictactoe');
    guest.setReady(true);
    await settle(tester);
    hostClient.startGame();
    await settle(tester);
    await settle(tester);

    // Make it the host's turn: if the guest is up first, let them move.
    if (hostClient.session!.latestState!['turn'] == guest.playerId) {
      guest.session!.sendAction({'cell': 8});
      await settle(tester);
    }
    final board = tester.getRect(find.byType(GridView));
    expect(
      board.width,
      greaterThanOrEqualTo(150),
      reason: 'board must stay usable in a small window',
    );
    expect(board.height, greaterThanOrEqualTo(150));

    await tester.tapAt(
      Offset(board.left + board.width / 6, board.top + board.height / 6),
    ); // top-left cell
    await settle(tester);
    final cells = (hostClient.session!.latestState!['board'] as List)
        .cast<String?>();
    expect(cells[0], hostClient.playerId);

    await tester.runAsync(() async {
      await guest.leave();
      await hostClient.leave();
      await host.close();
    });
  });
}
