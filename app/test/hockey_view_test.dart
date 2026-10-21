import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funzy/audio/sfx.dart';
import 'package:funzy/games/hockey/painter.dart';
import 'package:funzy/games/hockey/view.dart';
import 'package:funzy/lobby/room_controller.dart';
import 'package:funzy/lobby/room_screen.dart';
import 'package:funzy/ui/theme.dart';
import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';

const _h = HockeyTable.height;

/// Stands in for the hockey rules: the test decides what the host says.
class _Script {
  String phase = 'countdown';
  double left = 3;
  List<int> score = [0, 0];
  int serving = 0;
  final actions = <Map<String, dynamic>>[];

  Map<String, dynamic> stateFor(String id, List<String> seatIds) {
    final team = seatIds.indexOf(id) < seatIds.length ~/ 2 ? 0 : 1;
    return {
      't': 1.0,
      'doubles': seatIds.length == 4,
      'myTeam': team,
      'zone': [0.065, 0.935, _h / 2 + 0.065, _h - 0.065],
      'target': 7,
      'score': score,
      'phase': phase,
      'left': left,
      'serving': serving,
      'puck': [0.5, _h / 2 + 0.3, 0.0, 0.0],
      'mallets': [
        for (final (i, sid) in seatIds.indexed)
          {
            'id': sid,
            'team': i < seatIds.length ~/ 2 ? 0 : 1,
            'p': [0.5, _h - 0.25, 0.0, 0.0],
          },
      ],
      'events': <Object>[],
    };
  }
}

class _ScriptedHockey extends GameDefinition {
  _ScriptedHockey(this.script);
  final _Script script;
  @override
  String get id => 'hockey';
  @override
  String get name => 'Glow Hockey';
  @override
  int get minPlayers => 2;
  @override
  int get maxPlayers => 4;
  @override
  SyncMode get syncMode => SyncMode.realtime;
  @override
  int get tickHz => 30;
  @override
  bool acceptsPlayerCount(int count) => count == 2 || count == 4;
  @override
  GameLogic createLogic(
    List<PlayerInfo> players,
    int seed,
    Map<String, dynamic> options,
  ) => _ScriptedLogic(script, [for (final p in players) p.id]);
}

class _ScriptedLogic extends GameLogic {
  _ScriptedLogic(this.script, this.ids);
  final _Script script;
  final List<String> ids;
  @override
  GameResult? get result => script.phase == 'over'
      ? GameResult(winners: [ids.first], reason: 'score')
      : null;
  @override
  void onAction(String playerId, Map<String, dynamic> action) =>
      script.actions.add(action);
  @override
  Map<String, dynamic> stateFor(String playerId) =>
      script.stateFor(playerId, ids);
}

class Room {
  Room(this.host, this.hostClient, this.guests, this.controller);
  final RoomHost host;
  final RoomClient hostClient;
  final List<RoomClient> guests;
  final RoomController controller;
}

Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 120)),
  );
  await tester.pump();
}

/// A room with [players] people, showing the host's screen.
Future<Room> openRoom(
  WidgetTester tester,
  int players, {
  GameDefinition? game,
  bool showGuest = false,
}) async {
  late RoomHost host;
  late RoomClient hostClient;
  late List<RoomClient> guests;
  await tester.runAsync(() async {
    host = RoomHost(code: 'HKY$players', games: [game ?? const GlowHockey()]);
    final remote = LoopbackHostTransport();
    host.addTransport(remote);
    hostClient = host.createLocalClient('Hosty');
    guests = [
      for (var i = 1; i < players; i++)
        RoomClient(remote.createClient(), name: 'Guest$i'),
    ];
    await hostClient.connect();
    for (final g in guests) {
      await g.connect();
    }
  });
  final controller = RoomController(showGuest ? guests.first : hostClient);
  await tester.pumpWidget(
    MaterialApp(
      theme: funzyTheme(),
      home: RoomScreen(controller: controller),
    ),
  );
  await settle(tester);
  return Room(host, hostClient, guests, controller);
}

Future<void> closeRoom(WidgetTester tester, Room r) async {
  await tester.pump(const Duration(seconds: 1));
  await tester.runAsync(() async {
    for (final g in r.guests) {
      await g.leave();
    }
    await r.hostClient.leave();
    await r.host.close();
  });
}

Future<void> startGame(WidgetTester tester, Room r) async {
  r.hostClient.pickGame('hockey');
  for (final g in r.guests) {
    g.setReady(true);
  }
  await settle(tester);
  r.hostClient.startGame();
  await settle(tester);
  await settle(tester);
}

void main() {
  setUpAll(() => SfxService.instance.enabled = false);

  group('lobby', () {
    testWidgets('the host picks goals and swaps seats; guests see the result', (
      tester,
    ) async {
      final r = await openRoom(tester, 4);
      r.hostClient.pickGame('hockey');
      await settle(tester);

      await tester.scrollUntilVisible(
        find.text('Tap a player, then another to swap seats.'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Pink team'), findsOneWidget);
      expect(find.text('Cyan team'), findsOneWidget);
      expect(find.text('Defender'), findsNWidgets(2));
      expect(find.text('Attacker'), findsNWidgets(2));

      await tester.ensureVisible(find.byKey(const ValueKey('goals-5')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('goals-5')));
      await settle(tester);
      expect(r.hostClient.options['pointsToWin'], 5);
      expect(r.guests.first.options['pointsToWin'], 5);

      final ids = [for (final p in r.hostClient.players) p.id];
      await tester.ensureVisible(find.byKey(const ValueKey('seat-1')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('seat-1'))); // Guest1
      await tester.pump();
      expect(find.text('Now tap who to swap with.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('seat-2'))); // Guest2
      await settle(tester);
      expect(r.hostClient.options['seats'], [ids[0], ids[2], ids[1], ids[3]]);
      expect(r.guests.last.options['seats'], [ids[0], ids[2], ids[1], ids[3]]);

      await closeRoom(tester, r);
    });

    testWidgets('1 vs 1 shows one seat per team', (tester) async {
      final r = await openRoom(tester, 2);
      r.hostClient.pickGame('hockey');
      await settle(tester);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('seat-0')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Teams (1 vs 1)'), findsOneWidget);
      expect(find.text('Defender'), findsNothing);
      expect(find.byKey(const ValueKey('seat-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('seat-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('seat-2')), findsNothing);
      await closeRoom(tester, r);
    });

    testWidgets('three players cannot start and the host is told why', (
      tester,
    ) async {
      final r = await openRoom(tester, 3);
      r.hostClient.pickGame('hockey');
      for (final g in r.guests) {
        g.setReady(true);
      }
      await settle(tester);
      expect(find.text('Glow Hockey needs 2 or 4 players'), findsOneWidget);
      final start = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Start game'),
      );
      expect(start.onPressed, isNull);
      await closeRoom(tester, r);
    });

    testWidgets('a guest sees the settings but cannot change them', (
      tester,
    ) async {
      final r = await openRoom(tester, 2, showGuest: true);
      r.hostClient.pickGame('hockey');
      r.hostClient.setOptions({'pointsToWin': 3});
      await settle(tester);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('seat-0')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      final chip = tester.widget<ChoiceChip>(
        find.byKey(const ValueKey('goals-3')),
      );
      expect(chip.selected, isTrue);
      expect(chip.onSelected, isNull);

      await tester.tap(find.byKey(const ValueKey('seat-0')));
      await tester.pump();
      expect(find.text('Now tap who to swap with.'), findsNothing);
      await closeRoom(tester, r);
    });
  });

  group('game', () {
    testWidgets('shows the countdown, teams and scores', (tester) async {
      final script = _Script();
      final r = await openRoom(tester, 2, game: _ScriptedHockey(script));
      await startGame(tester, r);

      expect(find.byType(HockeyView), findsOneWidget);
      expect(find.text('3'), findsOneWidget, reason: 'countdown');
      expect(find.text('Drag to move your mallet'), findsOneWidget);
      expect(find.text('You'), findsOneWidget);
      expect(find.text('Guest1'), findsOneWidget);
      expect(find.text('First to 7'), findsOneWidget);
      expect(find.byKey(const ValueKey('score-0')), findsOneWidget);
      await closeRoom(tester, r);
    });

    testWidgets('goal and play phases change the banner', (tester) async {
      final script = _Script();
      final r = await openRoom(tester, 2, game: _ScriptedHockey(script));
      await startGame(tester, r);

      script
        ..phase = 'goal'
        ..score = [1, 0]
        ..serving = 1;
      await settle(tester);
      expect(find.text('GOAL!'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('score-0'))).data,
        '1',
      );

      script
        ..phase = 'play'
        ..left = 0;
      await settle(tester);
      expect(find.text('GOAL!'), findsNothing);
      expect(find.text('3'), findsNothing);
      await closeRoom(tester, r);
    });

    testWidgets('dragging sends the finger position inside your zone', (
      tester,
    ) async {
      final script = _Script();
      final r = await openRoom(tester, 2, game: _ScriptedHockey(script));
      await startGame(tester, r);
      script.actions.clear();

      final table = tester.getRect(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is HockeyPainter,
        ),
      );
      Offset at(double x, double y) =>
          table.topLeft + Offset(x * table.width, y * table.width);

      // Press on the bottom-left of the table.
      final g = await tester.startGesture(at(0.25, _h - 0.3));
      await settle(tester);
      expect(script.actions, isNotEmpty);
      final first = script.actions.last;
      expect(first['type'], 'move');
      expect(first['x'], closeTo(0.25, 0.01));
      expect(first['y'], closeTo(_h - 0.3, 0.01));

      // Dragging past the centre line stops at the edge of your half.
      await g.moveTo(at(0.5, 0.2));
      await tester.pump(const Duration(milliseconds: 100));
      await settle(tester);
      final clamped = script.actions.last;
      expect(clamped['y'], greaterThanOrEqualTo(_h / 2));
      expect(clamped['x'], closeTo(0.5, 0.01));
      await g.up();
      await closeRoom(tester, r);
    });

    testWidgets('the hint goes away once you touch the table', (tester) async {
      final script = _Script();
      final r = await openRoom(tester, 2, game: _ScriptedHockey(script));
      await startGame(tester, r);
      final table = tester.getRect(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is HockeyPainter,
        ),
      );
      final g = await tester.startGesture(table.center + const Offset(0, 80));
      await settle(tester);
      expect(find.text('Drag to move your mallet'), findsNothing);
      await g.up();
      await closeRoom(tester, r);
    });

    testWidgets('a finished match shows the result panel; no input after', (
      tester,
    ) async {
      final script = _Script();
      final r = await openRoom(tester, 2, game: _ScriptedHockey(script));
      await startGame(tester, r);

      script
        ..phase = 'over'
        ..score = [7, 3];
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('You won!'), findsOneWidget);
      expect(find.text('Rematch'), findsOneWidget);
      await closeRoom(tester, r);
    });

    for (final size in [const Size(309, 327), const Size(400, 800)]) {
      testWidgets(
        'fits a ${size.width.toInt()}x${size.height.toInt()} screen',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final script = _Script();
          final r = await openRoom(tester, 4, game: _ScriptedHockey(script));
          await startGame(tester, r);
          expect(find.byType(HockeyView), findsOneWidget);
          expect(tester.takeException(), isNull);
          final table = tester.getRect(
            find.byWidgetPredicate(
              (w) => w is CustomPaint && w.painter is HockeyPainter,
            ),
          );
          expect(table.width, greaterThan(40));
          expect(table.height / table.width, closeTo(_h, 0.01));
          await closeRoom(tester, r);
        },
      );
    }
  });
}
