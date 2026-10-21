import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funzy/audio/sfx.dart';
import 'package:funzy/games/registry.dart';
import 'package:funzy/lobby/game_tile.dart';
import 'package:funzy/lobby/home_screen.dart';
import 'package:funzy/lobby/room_controller.dart';
import 'package:funzy/lobby/room_screen.dart';
import 'package:funzy/lobby/solo_screen.dart';
import 'package:funzy/settings/app_settings.dart';
import 'package:funzy/ui/theme.dart';
import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart' show hasBot;

void main() {
  setUpAll(() => SfxService.instance.enabled = false);

  final playable = [
    for (final g in games)
      if (hasBot(g.definition.id)) g,
  ];

  Future<void> tall(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 4200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> pumpSolo(WidgetTester tester) async {
    await tall(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: funzyTheme(),
        home: const SoloScreen(playerName: 'Tester'),
      ),
    );
    // The solo room is made with async calls on loopback streams.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1)); // cards finish popping in
  }

  Future<void> pick(WidgetTester tester, String name) async {
    final tile = find.widgetWithText(GameTile, name.toUpperCase());
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
  }

  testWidgets('the home screen leads to Play vs AI', (tester) async {
    await tall(tester);
    await tester.pumpWidget(
      MaterialApp(theme: funzyTheme(), home: const HomeScreen()),
    );
    await tester.pump();
    final button = find.byKey(const Key('playSolo'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(SoloScreen), findsOneWidget);
    // Leave the solo room before the test ends.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('every game is offered, now that every game has a bot', (
    tester,
  ) async {
    await pumpSolo(tester);
    expect(find.byType(GameTile), findsNWidgets(playable.length));
    for (final g in playable) {
      expect(
        find.widgetWithText(GameTile, g.definition.name.toUpperCase()),
        findsOneWidget,
      );
    }
    expect(playable, hasLength(games.length));
    // Nothing to play until a game is picked.
    final play = tester.widget<FilledButton>(find.byKey(const Key('soloPlay')));
    expect(play.onPressed, isNull);
    await tester.pumpWidget(const SizedBox());
  });

  /// Presses Play and waits for the setup sheet to finish sliding up.
  Future<void> openSetup(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('soloPlay')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> closeSetup(WidgetTester tester) async {
    await tester.tapAt(const Offset(400, 20)); // the barrier above the sheet
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('picking a game asks nothing until Play is pressed', (
    tester,
  ) async {
    await pumpSolo(tester);
    await pick(tester, 'Tic-Tac-Toe');
    expect(find.byKey(const ValueKey('ai-hard')), findsNothing);
    expect(find.text('How hard?'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Play asks for the difficulty and the number of bots', (
    tester,
  ) async {
    await pumpSolo(tester);

    await pick(tester, 'Tic-Tac-Toe');
    await openSetup(tester);
    expect(find.text('How hard?'), findsOneWidget);
    for (final d in Difficulty.values) {
      expect(find.byKey(ValueKey('ai-${d.name}')), findsOneWidget);
    }
    expect(
      find.text('How many bots?'),
      findsNothing,
      reason: 'two-player games have just one possible opponent',
    );
    await closeSetup(tester);

    await pick(tester, 'Ludo');
    await openSetup(tester);
    expect(find.text('How many bots?'), findsOneWidget);
    for (final n in [1, 2, 3]) {
      expect(find.byKey(ValueKey('ai-opp-$n')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('ai-opp-4')), findsNothing);
    await closeSetup(tester);

    await pick(tester, 'Memory Match');
    await openSetup(tester);
    expect(find.text('Board size'), findsOneWidget);
    expect(find.byKey(const ValueKey('ai-hard')), findsOneWidget);
    await closeSetup(tester);

    await pick(tester, 'Glow Hockey');
    await openSetup(tester);
    // One against one, or two against two with a bot team-mate: never 2.
    expect(find.byKey(const ValueKey('ai-opp-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('ai-opp-2')), findsNothing);
    expect(find.byKey(const ValueKey('ai-opp-3')), findsOneWidget);
    await closeSetup(tester);

    await pick(tester, 'Tug of War');
    await openSetup(tester);
    for (final n in [1, 2, 3, 4, 5, 6, 7]) {
      expect(find.byKey(ValueKey('ai-opp-$n')), findsOneWidget);
    }
    await closeSetup(tester);

    await pick(tester, 'Snakes & Ladders');
    await openSetup(tester);
    expect(find.byKey(const ValueKey('ai-easy')), findsNothing);
    expect(find.textContaining('no difficulty to pick'), findsOneWidget);
    await closeSetup(tester);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the setup opens on the difficulty chosen in Settings', (
    tester,
  ) async {
    AppSettings.instance.setDifficulty(Difficulty.hard);
    addTearDown(() => AppSettings.instance.setDifficulty(Difficulty.medium));
    await pumpSolo(tester);
    await pick(tester, 'Tic-Tac-Toe');
    await openSetup(tester);
    bool selected(String key) =>
        tester.widget<ChoiceChip>(find.byKey(ValueKey(key))).selected;
    expect(selected('ai-hard'), isTrue);
    expect(selected('ai-medium'), isFalse);
    await closeSetup(tester);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('closing the setup without starting plays nothing', (
    tester,
  ) async {
    await pumpSolo(tester);
    await pick(tester, 'Tic-Tac-Toe');
    await openSetup(tester);
    await closeSetup(tester);
    expect(find.byType(RoomScreen), findsNothing);
    expect(find.byType(SoloScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Start seats the bots and starts the game', (tester) async {
    await pumpSolo(tester);
    await pick(tester, 'Ludo');
    await openSetup(tester);
    await tester.tap(find.byKey(const ValueKey('ai-hard')));
    await tester.tap(find.byKey(const ValueKey('ai-opp-3')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('soloStart')));
    // Seating the bots polls on timers; the test clock has to move for them.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    final room = tester.widget<RoomScreen>(find.byType(RoomScreen));
    final client = room.controller.client;
    expect(client.session?.gameId, 'ludo');
    expect(client.players, hasLength(4));
    expect([
      for (final p in client.players) p.name,
    ], containsAll([botName(Difficulty.hard, 0), botName(Difficulty.hard, 2)]));
    expect(room.controller.isSolo, isTrue);

    // Quitting asks first, and talks about the bots, not a room.
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Quit this game?'), findsOneWidget);
    await tester.tap(find.text('Quit'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(SoloScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
  });

  testWidgets('a bot answers a move in a real match', (tester) async {
    await tester.runAsync(() async {
      final controller = await RoomController.solo(name: 'Me');
      controller.client.pickGame('tictactoe');
      await controller.startVsBots(
        gameId: 'tictactoe',
        difficulty: Difficulty.hard,
        count: 1,
      );
      final client = controller.client;
      Future<void> until(bool Function() ok) async {
        final end = DateTime.now().add(const Duration(seconds: 8));
        while (!ok() && DateTime.now().isBefore(end)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(ok(), isTrue);
      }

      await until(() => client.session?.latestState != null);
      final me = client.playerId;
      // Whoever is X goes first; let the bot open if it is X.
      await until(() => client.session!.latestState!['turn'] == me);
      client.session!.sendAction({'cell': 4});
      await until(
        () =>
            (client.session!.latestState!['board'] as List)
                .where((c) => c != null)
                .length >=
            2,
      );
      expect(client.lastError, isNull);
      controller.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
  });
}
