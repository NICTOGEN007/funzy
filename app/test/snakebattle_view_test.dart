import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funzy/audio/sfx.dart';
import 'package:funzy/games/snakebattle/painter.dart';
import 'package:funzy/games/snakebattle/view.dart';
import 'package:funzy/lobby/room_controller.dart';
import 'package:funzy/lobby/room_screen.dart';
import 'package:funzy/ui/theme.dart';
import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';

int _c(int x, int y) => SnakeArena.cell(x, y);

/// The real Snake Battle rules, but the clock only moves when a test says so.
class FrozenSnakes extends GameDefinition {
  late SnakeBattleLogic logic;
  final actions = <Map<String, dynamic>>[];

  @override
  String get id => 'snakebattle';
  @override
  String get name => 'Snake Battle';
  @override
  int get minPlayers => 2;
  @override
  int get maxPlayers => 6;
  @override
  SyncMode get syncMode => SyncMode.realtime;
  @override
  GameLogic createLogic(
    List<PlayerInfo> players,
    int seed,
    Map<String, dynamic> options,
  ) {
    logic = SnakeBattleLogic(players, seed, options);
    return FrozenLogic(logic, actions);
  }
}

class FrozenLogic extends GameLogic {
  FrozenLogic(this.inner, this.actions);
  final SnakeBattleLogic inner;
  final List<Map<String, dynamic>> actions;

  @override
  GameResult? get result => inner.result;
  @override
  void onAction(String playerId, Map<String, dynamic> action) {
    actions.add(action);
    inner.onAction(playerId, action);
  }

  @override
  void onPlayerLeft(String playerId) => inner.onPlayerLeft(playerId);
  @override
  Map<String, dynamic> stateFor(String playerId) => inner.stateFor(playerId);
}

extension on SnakeBattleLogic {
  /// Runs the game clock by [seconds].
  void run(double seconds) {
    for (var i = 0; i < (seconds * 10).round(); i++) {
      tick(const Duration(milliseconds: 100));
    }
  }
}

class Room {
  Room(this.host, this.hostClient, this.guests, this.controller, this.game);
  final RoomHost host;
  final RoomClient hostClient;
  final List<RoomClient> guests;
  final RoomController controller;
  final FrozenSnakes game;

  SnakeBattleLogic get logic => game.logic;
  String get me => hostClient.playerId!;
  String get other => guests.first.playerId!;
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
  bool showGuest = false,
}) async {
  final game = FrozenSnakes();
  late RoomHost host;
  late RoomClient hostClient;
  late List<RoomClient> guests;
  await tester.runAsync(() async {
    host = RoomHost(code: 'SNK$players', games: [game]);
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
  return Room(host, hostClient, guests, controller, game);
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
  r.hostClient.pickGame('snakebattle');
  for (final g in r.guests) {
    g.setReady(true);
  }
  await settle(tester);
  r.hostClient.startGame();
  await settle(tester);
  await settle(tester);
}

/// Starts a game and runs the countdown out so the snakes are moving.
Future<void> startPlaying(WidgetTester tester, Room r) async {
  await startGame(tester, r);
  r.logic.run(3.1);
  r.logic.setFood(const []);
  await settle(tester);
}

SnakePainter _painter(WidgetTester tester) =>
    tester
            .widget<CustomPaint>(
              find.byWidgetPredicate(
                (w) => w is CustomPaint && w.painter is SnakePainter,
              ),
            )
            .painter!
        as SnakePainter;

Rect _board(WidgetTester tester) => tester.getRect(
  find.byWidgetPredicate((w) => w is CustomPaint && w.painter is SnakePainter),
);

String _banner(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey('snake-banner'))).data!;

void main() {
  setUpAll(() => SfxService.instance.enabled = false);

  group('lobby', () {
    testWidgets('the host picks rounds and speed; guests see the result', (
      tester,
    ) async {
      final r = await openRoom(tester, 2);
      r.hostClient.pickGame('snakebattle');
      await settle(tester);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('speed-2')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Single round'), findsOneWidget);
      expect(find.text('First to 2'), findsOneWidget);
      expect(find.text('First to 3'), findsOneWidget);
      expect(find.text('Chill'), findsOneWidget);
      expect(find.text('Normal'), findsOneWidget);
      expect(find.text('Fast'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey('rounds-3')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('rounds-3')));
      await settle(tester);
      await tester.ensureVisible(find.byKey(const ValueKey('speed-2')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('speed-2')));
      await settle(tester);
      expect(r.hostClient.options['roundsToWin'], 3);
      expect(r.hostClient.options['speed'], 2);
      expect(r.guests.first.options['roundsToWin'], 3);
      expect(r.guests.first.options['speed'], 2);
      await closeRoom(tester, r);
    });

    testWidgets('a guest sees the settings but cannot change them', (
      tester,
    ) async {
      final r = await openRoom(tester, 2, showGuest: true);
      r.hostClient.pickGame('snakebattle');
      r.hostClient.setOptions({'roundsToWin': 3, 'speed': 0});
      await settle(tester);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('speed-0')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      final rounds = tester.widget<ChoiceChip>(
        find.byKey(const ValueKey('rounds-3')),
      );
      expect(rounds.selected, isTrue);
      expect(rounds.onSelected, isNull);
      final speed = tester.widget<ChoiceChip>(
        find.byKey(const ValueKey('speed-0')),
      );
      expect(speed.selected, isTrue);
      expect(speed.onSelected, isNull);
      await closeRoom(tester, r);
    });

    testWidgets('three players can start; one alone cannot', (tester) async {
      final r = await openRoom(tester, 1);
      r.hostClient.pickGame('snakebattle');
      await settle(tester);
      expect(find.text('Waiting for players (1/2)'), findsOneWidget);
      await closeRoom(tester, r);

      final r3 = await openRoom(tester, 3);
      r3.hostClient.pickGame('snakebattle');
      for (final g in r3.guests) {
        g.setReady(true);
      }
      await settle(tester);
      final start = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Start game'),
      );
      expect(start.onPressed, isNotNull);
      await closeRoom(tester, r3);
    });
  });

  group('game', () {
    testWidgets('shows the countdown, a steering hint, players and clock', (
      tester,
    ) async {
      final r = await openRoom(tester, 2);
      await startGame(tester, r);

      expect(find.byType(SnakeBattleView), findsOneWidget);
      expect(find.text('Snake Battle'), findsOneWidget); // app bar title
      expect(_banner(tester), '3');
      expect(find.textContaining('Swipe to steer'), findsOneWidget);
      expect(find.text('ROUND 1'), findsOneWidget);
      expect(find.text('1:30'), findsOneWidget);
      expect(find.text('FIRST TO 2'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(ValueKey('chip-${r.me}'))).data,
        'You',
      );
      expect(
        tester.widget<Text>(find.byKey(ValueKey('chip-${r.other}'))).data,
        'Guest1',
      );
      final scene = _painter(tester).scene;
      expect(scene.snakes, hasLength(2));
      expect(scene.snakes.where((s) => s.mine), hasLength(1));
      expect(scene.food, hasLength(3));
      expect(scene.youLabel, isTrue);
      await closeRoom(tester, r);
    });

    testWidgets('GO! appears when play starts, then the banner clears', (
      tester,
    ) async {
      final r = await openRoom(tester, 2);
      await startGame(tester, r);
      r.logic.run(3.1);
      await settle(tester);
      expect(_banner(tester), 'GO!');
      expect(_painter(tester).scene.youLabel, isFalse);

      await tester.pump(const Duration(seconds: 1));
      await settle(tester); // the next snapshot rebuilds the overlay
      expect(find.byKey(const ValueKey('snake-banner')), findsNothing);
      await closeRoom(tester, r);
    });

    testWidgets('snakes slide towards the next cell between moves', (
      tester,
    ) async {
      final r = await openRoom(tester, 2);
      await startPlaying(tester, r);
      r.logic.place(r.me, [_c(8, 10), _c(7, 10), _c(6, 10)], 'r');
      r.logic.place(r.other, [_c(8, 20), _c(7, 20), _c(6, 20)], 'r');
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 40));

      final mine = _painter(tester).scene.snakes.firstWhere((s) => s.mine);
      final head = mine.points.first;
      expect(head.dy, closeTo(10.5, 1e-6));
      expect(head.dx, greaterThan(8.5), reason: 'ahead of its cell');
      expect(head.dx, lessThanOrEqualTo(9.5));
      final tail = mine.points.last;
      expect(tail.dx, greaterThan(6.5), reason: 'tail follows the head in');
      expect(tail.dx, lessThanOrEqualTo(7.5));
      expect(mine.heading, const Offset(1, 0));
      await closeRoom(tester, r);
    });

    testWidgets('the tail holds still when an apple is about to be eaten', (
      tester,
    ) async {
      final r = await openRoom(tester, 2);
      await startPlaying(tester, r);
      r.logic.place(r.me, [_c(8, 10), _c(7, 10), _c(6, 10)], 'r');
      r.logic.place(r.other, [_c(8, 20), _c(7, 20), _c(6, 20)], 'r');
      r.logic.setFood([_c(9, 10)]);
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 40));

      final mine = _painter(tester).scene.snakes.firstWhere((s) => s.mine);
      expect(mine.points.last, const Offset(6.5, 10.5));
      await closeRoom(tester, r);
    });

    testWidgets('swiping steers: each stroke sends the direction it went', (
      tester,
    ) async {
      final r = await openRoom(tester, 2);
      await startPlaying(tester, r);
      r.game.actions.clear();

      final g = await tester.startGesture(_board(tester).center);
      await g.moveBy(const Offset(40, 0));
      await settle(tester);
      expect(r.game.actions.last, {'type': 'turn', 'dir': 'r'});
      await g.moveBy(const Offset(0, -40));
      await settle(tester);
      expect(r.game.actions.last, {'type': 'turn', 'dir': 'u'});
      await g.moveBy(const Offset(-40, 0));
      await settle(tester);
      expect(r.game.actions.last, {'type': 'turn', 'dir': 'l'});
      await g.moveBy(const Offset(0, 40));
      await settle(tester);
      expect(r.game.actions.last, {'type': 'turn', 'dir': 'd'});
      expect(r.game.actions, hasLength(4));
      await g.up();
      await closeRoom(tester, r);
    });

    testWidgets('a tiny wobble is not a swipe', (tester) async {
      final r = await openRoom(tester, 2);
      await startPlaying(tester, r);
      r.game.actions.clear();
      final g = await tester.startGesture(_board(tester).center);
      await g.moveBy(const Offset(3, 2));
      await settle(tester);
      expect(r.game.actions, isEmpty);
      await g.up();
      await closeRoom(tester, r);
    });

    testWidgets('arrow keys and WASD steer too', (tester) async {
      final r = await openRoom(tester, 2);
      await startPlaying(tester, r);
      r.game.actions.clear();

      for (final (key, dir) in [
        (LogicalKeyboardKey.arrowRight, 'r'),
        (LogicalKeyboardKey.keyW, 'u'),
        (LogicalKeyboardKey.arrowLeft, 'l'),
        (LogicalKeyboardKey.keyS, 'd'),
      ]) {
        await tester.sendKeyEvent(key);
        await settle(tester);
        expect(r.game.actions.last, {'type': 'turn', 'dir': dir});
      }
      await closeRoom(tester, r);
    });

    testWidgets('you can pre-steer during the countdown', (tester) async {
      final r = await openRoom(tester, 2);
      await startGame(tester, r);
      r.game.actions.clear();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await settle(tester);
      expect(r.game.actions, [
        {'type': 'turn', 'dir': 'r'},
      ]);
      await closeRoom(tester, r);
    });

    testWidgets('a crashed snake fades, its chip dims and it cannot steer', (
      tester,
    ) async {
      final r = await openRoom(tester, 2);
      await startPlaying(tester, r);
      r.logic.place(r.me, [_c(0, 10), _c(1, 10), _c(2, 10)], 'l');
      r.logic.place(r.other, [_c(8, 20), _c(7, 20), _c(6, 20)], 'r');
      await settle(tester);
      expect(_painter(tester).scene.snakes, hasLength(2));

      r.logic.stepOnce(); // I hit the wall
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 50));
      final scene = _painter(tester).scene;
      expect(scene.snakes, hasLength(1));
      expect(scene.ghosts, hasLength(1));
      expect(scene.bursts, hasLength(1));
      final chip = find.ancestor(
        of: find.byKey(ValueKey('chip-${r.me}')),
        matching: find.byType(Opacity),
      );
      expect(tester.widget<Opacity>(chip.first).opacity, 0.4);

      r.game.actions.clear();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await settle(tester);
      expect(r.game.actions, isEmpty, reason: 'nothing to steer any more');

      // Effects age frame by frame (each frame counts for at most 50 ms).
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(_painter(tester).scene.ghosts, isEmpty);
      expect(_painter(tester).scene.bursts, isEmpty);
      await closeRoom(tester, r);
    });

    testWidgets('the round ends with a banner, then the next round starts', (
      tester,
    ) async {
      final r = await openRoom(tester, 2);
      await startPlaying(tester, r);
      r.logic.place(r.me, [_c(8, 10), _c(7, 10), _c(6, 10)], 'r');
      r.logic.place(r.other, [_c(0, 20), _c(1, 20), _c(2, 20)], 'l');
      r.logic.stepOnce();
      await settle(tester);
      expect(_banner(tester), 'ROUND WON!');
      expect(find.text('Last snake alive'), findsOneWidget);

      r.logic.run(2.5);
      await settle(tester);
      expect(find.text('ROUND 2'), findsWidgets);
      expect(_banner(tester), '2');
      await closeRoom(tester, r);
    });

    testWidgets('when you lose the round the winner is named', (tester) async {
      final r = await openRoom(tester, 2);
      await startPlaying(tester, r);
      r.logic.place(r.me, [_c(0, 10), _c(1, 10), _c(2, 10)], 'l');
      r.logic.place(r.other, [_c(8, 20), _c(7, 20), _c(6, 20)], 'r');
      r.logic.stepOnce();
      await settle(tester);
      expect(_banner(tester), 'GUEST1 WINS');
      await closeRoom(tester, r);
    });

    testWidgets('a round nobody wins is called a draw', (tester) async {
      final r = await openRoom(tester, 2);
      await startPlaying(tester, r);
      r.logic.place(r.me, [_c(5, 10), _c(4, 10), _c(3, 10)], 'r');
      r.logic.place(r.other, [_c(7, 10), _c(8, 10), _c(9, 10)], 'l');
      r.logic.stepOnce();
      await settle(tester);
      expect(_banner(tester), 'DRAW');
      expect(find.text('Everyone crashed'), findsOneWidget);
      await closeRoom(tester, r);
    });

    testWidgets('time running out is announced', (tester) async {
      final r = await openRoom(tester, 2);
      await startPlaying(tester, r);
      r.logic.place(r.me, [_c(8, 10), _c(7, 10), _c(6, 10), _c(5, 10)], 'r');
      r.logic.place(r.other, [_c(8, 20), _c(7, 20), _c(6, 20)], 'r');
      r.logic.setClock(0.05);
      r.logic.run(0.2);
      await settle(tester);
      expect(_banner(tester), 'ROUND WON!');
      expect(find.text("Time's up"), findsOneWidget);
      await closeRoom(tester, r);
    });

    testWidgets('winning the match shows the result panel', (tester) async {
      final r = await openRoom(tester, 2);
      r.hostClient.pickGame('snakebattle'); // picking a game resets options
      r.hostClient.setOptions({'roundsToWin': 1});
      await settle(tester);
      await startPlaying(tester, r);
      r.logic.place(r.me, [_c(8, 10), _c(7, 10), _c(6, 10)], 'r');
      r.logic.place(r.other, [_c(0, 20), _c(1, 20), _c(2, 20)], 'l');
      r.logic.stepOnce();
      r.logic.run(2.5);
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('You won!'), findsOneWidget);
      expect(find.text('Rematch'), findsOneWidget);
      await closeRoom(tester, r);
    });

    testWidgets('round wins show as pips in a longer match', (tester) async {
      final r = await openRoom(tester, 2);
      await startPlaying(tester, r);
      r.logic.place(r.me, [_c(8, 10), _c(7, 10), _c(6, 10)], 'r');
      r.logic.place(r.other, [_c(0, 20), _c(1, 20), _c(2, 20)], 'l');
      r.logic.stepOnce();
      await settle(tester);

      final pips = find.descendant(
        of: find.ancestor(
          of: find.byKey(ValueKey('chip-${r.me}')),
          matching: find.byType(Column),
        ),
        matching: find.byWidgetPredicate(
          (w) =>
              w is Container &&
              w.decoration is BoxDecoration &&
              (w.decoration! as BoxDecoration).shape == BoxShape.circle,
        ),
      );
      final filled = tester
          .widgetList<Container>(pips)
          .where(
            (c) => (c.decoration! as BoxDecoration).color != Colors.transparent,
          )
          .length;
      expect(filled, greaterThanOrEqualTo(1));
      await closeRoom(tester, r);
    });

    for (final size in [const Size(309, 327), const Size(400, 800)]) {
      testWidgets(
        'six snakes fit a ${size.width.toInt()}x${size.height.toInt()} '
        'screen',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final r = await openRoom(tester, 6);
          await startPlaying(tester, r);
          expect(find.byType(SnakeBattleView), findsOneWidget);
          expect(tester.takeException(), isNull);
          final board = _board(tester);
          expect(board.width, greaterThan(40));
          expect(
            board.width / board.height,
            closeTo(SnakeArena.cols / SnakeArena.rows, 0.01),
          );
          expect(_painter(tester).scene.snakes, hasLength(6));
          await closeRoom(tester, r);
        },
      );
    }
  });
}
