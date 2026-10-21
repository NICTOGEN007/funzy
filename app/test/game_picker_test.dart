import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funzy/audio/sfx.dart';
import 'package:funzy/games/registry.dart';
import 'package:funzy/lobby/game_tile.dart';
import 'package:funzy/lobby/room_controller.dart';
import 'package:funzy/lobby/room_screen.dart';
import 'package:funzy/ui/theme.dart';
import 'package:funzy_core/funzy_core.dart';

void main() {
  setUpAll(() => SfxService.instance.enabled = false);

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await tester.pump();
  }

  Future<(RoomHost, RoomClient, RoomClient)> open(
    WidgetTester tester, {
    required bool showGuest,
  }) async {
    final host = RoomHost(
      code: 'PICK01',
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
    await tester.pumpWidget(
      MaterialApp(
        theme: funzyTheme(),
        home: RoomScreen(
          controller: RoomController(showGuest ? guest : hostClient),
        ),
      ),
    );
    await settle(tester);
    await tester.pump(const Duration(seconds: 1)); // cards finish popping in
    return (host, hostClient, guest);
  }

  Future<void> close(
    WidgetTester tester,
    RoomHost host,
    RoomClient hostClient,
    RoomClient guest,
  ) => tester.runAsync(() async {
    await guest.leave();
    await hostClient.leave();
    await host.close();
  });

  /// A tall window, so the lobby builds every card (a ListView only builds
  /// what is near the screen).
  void tallWindow(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Finder tile(String name) => find.widgetWithText(GameTile, name.toUpperCase());

  testWidgets('every game is a card; the host taps one to pick it', (
    tester,
  ) async {
    tallWindow(tester);
    final (host, hostClient, guest) = await open(tester, showGuest: false);
    expect(find.byType(GameTile), findsNWidgets(games.length));

    for (final g in games) {
      await tester.ensureVisible(tile(g.definition.name));
      await tester.pump();
      expect(tile(g.definition.name), findsOneWidget);
      expect(find.text(g.definition.playerCountHint), findsWidgets);
    }
    expect(
      tester
          .widgetList<GameTile>(find.byType(GameTile))
          .where((t) => t.selected),
      isEmpty,
    );

    await tester.ensureVisible(tile('Snake Battle'));
    await tester.pump();
    await tester.tap(tile('Snake Battle'));
    await settle(tester);
    expect(hostClient.pickedGameId, 'snakebattle');
    final selected = tester
        .widgetList<GameTile>(find.byType(GameTile))
        .where((t) => t.selected)
        .toList();
    expect(selected.map((t) => t.name), ['Snake Battle']);
    await close(tester, host, hostClient, guest);
  });

  testWidgets('a guest sees the pick but cannot change it', (tester) async {
    final (host, hostClient, guest) = await open(tester, showGuest: true);
    hostClient.pickGame('hockey');
    await settle(tester);

    expect(
      tester
          .widgetList<GameTile>(find.byType(GameTile))
          .where((t) => t.selected)
          .map((t) => t.name),
      ['Glow Hockey'],
    );
    expect(
      tester
          .widgetList<GameTile>(find.byType(GameTile))
          .every((t) => t.onTap == null),
      isTrue,
    );
    await close(tester, host, hostClient, guest);
  });

  testWidgets('fits a narrow phone without overflowing', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final (host, hostClient, guest) = await open(tester, showGuest: false);
    for (final g in games) {
      await tester.scrollUntilVisible(
        tile(g.definition.name),
        200,
        scrollable: find.byType(Scrollable).first,
      );
    }
    expect(tester.takeException(), isNull);
    await close(tester, host, hostClient, guest);
  });
}
