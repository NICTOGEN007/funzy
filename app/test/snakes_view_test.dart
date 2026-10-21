import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funzy/audio/sfx.dart';
import 'package:funzy/games/registry.dart';
import 'package:funzy/games/snakesladders/die.dart';
import 'package:funzy/lobby/room_controller.dart';
import 'package:funzy/lobby/room_screen.dart';
import 'package:funzy/ui/theme.dart';
import 'package:funzy_core/funzy_core.dart';

class RoomFixture {
  RoomFixture(this.host, this.hostClient, this.guests, this.controller);
  final RoomHost host;
  final RoomClient hostClient;
  final List<RoomClient> guests;
  final RoomController controller;

  List<RoomClient> get all => [hostClient, ...guests];
  Map<String, dynamic> get state => hostClient.session!.latestState!;
  RoomClient clientFor(String id) => all.firstWhere((c) => c.playerId == id);
}

Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 60)),
  );
  await tester.pump();
}

Future<RoomFixture> startSnakes(WidgetTester tester, int players) async {
  final host = RoomHost(
    code: 'SNK$players',
    games: [for (final g in games) g.definition],
  );
  final remote = LoopbackHostTransport();
  host.addTransport(remote);
  final hostClient = host.createLocalClient('Hosty');
  final guests = [
    for (var i = 1; i < players; i++)
      RoomClient(remote.createClient(), name: 'Guest$i'),
  ];
  await tester.runAsync(() async {
    await hostClient.connect();
    for (final g in guests) {
      await g.connect();
    }
  });
  final controller = RoomController(hostClient);
  await tester.pumpWidget(
    MaterialApp(
      theme: funzyTheme(),
      home: RoomScreen(controller: controller),
    ),
  );
  await settle(tester);
  hostClient.pickGame('snakesladders');
  for (final g in guests) {
    g.setReady(true);
  }
  await settle(tester);
  hostClient.startGame();
  await settle(tester);
  await settle(tester);
  return RoomFixture(host, hostClient, guests, controller);
}

Future<void> closeRoom(WidgetTester tester, RoomFixture r) async {
  // Let any running move animation finish before the test ends.
  await tester.pump(const Duration(seconds: 5));
  await tester.runAsync(() async {
    for (final g in r.guests) {
      await g.leave();
    }
    await r.hostClient.leave();
    await r.host.close();
  });
}

void main() {
  setUpAll(() => SfxService.instance.enabled = false);

  /// Lets the host process a message and the move animation play out.
  Future<void> playOut(WidgetTester tester) async {
    await settle(tester);
    await tester.pump(const Duration(seconds: 6));
  }

  testWidgets('tapping the die rolls; the piece hops one square at a time', (
    tester,
  ) async {
    final r = await startSnakes(tester, 2);

    // Get to the host's turn.
    if (r.state['turn'] != r.hostClient.playerId) {
      r.guests.first.session!.sendAction({'roll': true});
      await playOut(tester);
    }
    expect(r.state['turn'], r.hostClient.playerId);
    expect(find.text('Your turn. Tap the die!'), findsOneWidget);
    expect(
      find.widgetWithText(FilledButton, 'Roll the die'),
      findsNothing,
      reason: 'the roll button is gone; the die is the control',
    );

    final strip = find.textContaining('You  ');
    int shownSquare() =>
        int.parse(tester.widget<Text>(strip).data!.split('  ').last);

    final movesBefore = r.state['moves'] as int;
    await tester.tap(find.byType(DieFace));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );

    final seen = <int>[];
    for (var i = 0; i < 160; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      final square = shownSquare();
      if (seen.isEmpty || seen.last != square) seen.add(square);
    }

    expect(r.state['moves'], movesBefore + 1);
    final last = r.state['lastMove'] as Map;
    expect(last['player'], r.hostClient.playerId);
    final from = last['from'] as int;
    final landed = last['landed'] as int;
    final to = last['to'] as int;
    expect(seen, [
      from,
      for (var q = from + 1; q <= landed; q++) q,
      if (to != landed) to,
    ], reason: 'one square at a time, then the snake or ladder');

    expect(find.text('Waiting for Guest1...'), findsOneWidget);
    expect(find.textContaining('You rolled ${last['die']}'), findsOneWidget);
    await closeRoom(tester, r);
  });

  testWidgets('tapping the die out of turn does nothing', (tester) async {
    final r = await startSnakes(tester, 2);
    if (r.state['turn'] == r.hostClient.playerId) {
      r.hostClient.session!.sendAction({'roll': true});
      await playOut(tester);
    }
    // It is the guest's turn.
    expect(find.text('Waiting for Guest1...'), findsOneWidget);
    final moves = r.state['moves'];
    await tester.tap(find.byType(DieFace));
    await playOut(tester);
    expect(r.state['moves'], moves);
    expect(r.hostClient.lastError, isNull);
    await closeRoom(tester, r);
  });

  for (final size in [const Size(400, 800), const Size(309, 327)]) {
    testWidgets('eight players fit without overflow at ${size.width.toInt()}x'
        '${size.height.toInt()}', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);

      final r = await startSnakes(tester, 8);
      expect((r.state['order'] as List).length, 8);

      // Play a full round so pieces spread across the board.
      for (var i = 0; i < 8; i++) {
        final mover = r.clientFor(r.state['turn'] as String);
        mover.session!.sendAction({'roll': true});
        await settle(tester);
        await tester.pump(const Duration(seconds: 6));
      }
      expect(r.state['moves'], 8);
      expect(tester.takeException(), isNull);
      await closeRoom(tester, r);
    });
  }

  testWidgets('a rematch resets every piece to the start', (tester) async {
    final r = await startSnakes(tester, 2);
    // Fast-forward: players alternate rolls until someone wins.
    var guard = 0;
    while (r.hostClient.session!.result == null && guard++ < 400) {
      final mover = r.clientFor(r.state['turn'] as String);
      mover.session!.sendAction({'roll': true});
      await settle(tester);
    }
    expect(
      r.hostClient.session!.result,
      isNotNull,
      reason: 'someone should reach 100 eventually',
    );
    await tester.pump(const Duration(seconds: 30));
    await tester.pump(const Duration(seconds: 30));

    r.hostClient.rematch();
    await settle(tester);
    await settle(tester);
    await tester.pump(const Duration(seconds: 2));
    final positions = (r.state['positions'] as Map).values;
    expect(positions.every((p) => p == 0), isTrue);
    expect(find.text('Rematch'), findsNothing);
    await closeRoom(tester, r);
  });
}
