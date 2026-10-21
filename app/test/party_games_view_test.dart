import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funzy/audio/sfx.dart';
import 'package:funzy/games/connect4/view.dart';
import 'package:funzy/games/dotsboxes/view.dart';
import 'package:funzy/games/ludo/painter.dart';
import 'package:funzy/games/ludo/view.dart';
import 'package:funzy/games/memory/view.dart';
import 'package:funzy/games/snakesladders/die.dart';
import 'package:funzy/lobby/room_controller.dart';
import 'package:funzy/lobby/room_screen.dart';
import 'package:funzy/ui/theme.dart';
import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';

/// A real Ludo, but with chosen dice and starting squares.
class _RiggedLudo extends GameDefinition {
  _RiggedLudo(this.dice, this.start);
  final List<int> dice;
  final List<int> start;
  @override
  String get id => 'ludo';
  @override
  String get name => 'Ludo';
  @override
  int get minPlayers => 2;
  @override
  int get maxPlayers => 4;
  @override
  SyncMode get syncMode => SyncMode.turnBased;
  @override
  GameLogic createLogic(
    List<PlayerInfo> players,
    int seed,
    Map<String, dynamic> options,
  ) => LudoLogic(
    players,
    seed,
    dice: _Dice(dice),
    start: {for (final p in players) p.id: start},
  );
}

class _Dice implements Random {
  _Dice(this.faces);
  final List<int> faces;
  int i = 0;
  @override
  int nextInt(int max) => (i < faces.length ? faces[i++] : 1) - 1;
  @override
  bool nextBool() => false;
  @override
  double nextDouble() => 0;
}

class PartyRoom {
  PartyRoom(this.host, this.me, this.guest, this.controller);
  final RoomHost host;
  final RoomClient me;
  final RoomClient guest;
  final RoomController controller;

  /// Every guest, when a test opens a room with more than one.
  List<RoomClient> extra = const [];
  Map<String, dynamic> get state => me.session!.latestState!;
}

/// Pumps [ms] of animation in 50 ms frames (a ticker's frame step is capped,
/// so one long pump would barely move anything).
Future<void> advance(WidgetTester tester, int ms) async {
  for (var t = 0; t < ms; t += 50) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> settle(WidgetTester tester, [int ms = 120]) async {
  await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
  await tester.pump();
}

/// Starts [game] with the host (shown on screen) and one guest.
Future<PartyRoom> open(
  WidgetTester tester,
  GameDefinition game, {
  Map<String, dynamic> options = const {},
}) async {
  late RoomHost host;
  late RoomClient me, guest;
  await tester.runAsync(() async {
    host = RoomHost(code: 'PTY${game.id.length}', games: [game]);
    final remote = LoopbackHostTransport();
    host.addTransport(remote);
    me = host.createLocalClient('Hosty');
    guest = RoomClient(remote.createClient(), name: 'Guesty');
    await me.connect();
    await guest.connect();
  });
  final controller = RoomController(me);
  await tester.pumpWidget(
    MaterialApp(
      theme: funzyTheme(),
      home: RoomScreen(controller: controller),
    ),
  );
  await settle(tester);
  me.pickGame(game.id);
  if (options.isNotEmpty) {
    me.setOptions(options); // after picking: picking clears them
  }
  guest.setReady(true);
  await settle(tester);
  me.startGame();
  await settle(tester);
  await settle(tester);
  return PartyRoom(host, me, guest, controller);
}

Future<void> close(WidgetTester tester, PartyRoom r) async {
  await tester.pump(const Duration(seconds: 1));
  await tester.runAsync(() async {
    await r.guest.leave();
    await r.me.leave();
    await r.host.close();
  });
}

void main() {
  setUpAll(() => SfxService.instance.enabled = false);

  group('Connect 4', () {
    Offset column(WidgetTester tester, int c) {
      final r = tester.getRect(find.byKey(const ValueKey('c4-board')));
      return Offset(r.left + (c + 0.5) * r.width / 7, r.bottom - r.width / 14);
    }

    /// Makes it the host's turn by letting the guest drop one disc first.
    Future<void> myTurn(WidgetTester tester, PartyRoom r) async {
      if (r.state['turn'] != r.me.playerId) {
        r.guest.session!.sendAction({'col': 6});
        await settle(tester);
      }
      expect(r.state['turn'], r.me.playerId);
    }

    testWidgets('a tap on a column drops your disc there', (tester) async {
      final r = await open(tester, const Connect4());
      expect(find.byType(Connect4View), findsOneWidget);
      await myTurn(tester, r);
      expect(find.text('Your turn: tap a column'), findsOneWidget);
      await tester.tapAt(column(tester, 2));
      await settle(tester);
      expect((r.state['board'] as List)[5 * 7 + 2], r.me.playerId);
      expect(find.textContaining('Waiting for'), findsOneWidget);
      await close(tester, r);
    });

    testWidgets('taps are ignored when it is not your turn', (tester) async {
      final r = await open(tester, const Connect4());
      await myTurn(tester, r);
      await tester.tapAt(column(tester, 0));
      await settle(tester);
      final before = List.of(r.state['board'] as List);
      await tester.tapAt(column(tester, 1));
      await settle(tester);
      expect(r.state['board'], before);
      await close(tester, r);
    });

    testWidgets('a win is shown and ends the game', (tester) async {
      final r = await open(tester, const Connect4());
      await myTurn(tester, r);
      // Host plays columns 0..3, the guest answers on top in 6.
      for (var c = 0; c < 4; c++) {
        await tester.tapAt(column(tester, c));
        await settle(tester);
        if (c < 3) {
          r.guest.session!.sendAction({'col': 5 + c % 2});
          await settle(tester);
        }
      }
      expect(r.state['win'], isNotNull);
      expect(r.state['turn'], isNull);
      expect(r.me.session!.result?.winners, [r.me.playerId]);
      await tester.pump(const Duration(seconds: 1));
      await close(tester, r);
    });

    for (final size in [
      const Size(309, 327),
      const Size(400, 800),
      const Size(900, 500),
    ]) {
      testWidgets('fits ${size.width.toInt()}x${size.height.toInt()}', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final r = await open(tester, const Connect4());
        expect(tester.takeException(), isNull);
        await close(tester, r);
      });
    }
  });

  group('Dots & Boxes', () {
    Offset onLine(WidgetTester tester, int line) {
      final rect = tester.getRect(find.byKey(const ValueKey('dots-board')));
      return rect.topLeft + DotsGeometry(rect.width).midpoint(line);
    }

    Future<void> myTurn(WidgetTester tester, PartyRoom r) async {
      if (r.state['turn'] != r.me.playerId) {
        r.guest.session!.sendAction({'line': 59});
        await settle(tester);
      }
      expect(r.state['turn'], r.me.playerId);
    }

    testWidgets('tapping a line draws it for you', (tester) async {
      final r = await open(tester, const DotsBoxes());
      expect(find.byType(DotsBoxesView), findsOneWidget);
      await myTurn(tester, r);
      expect(find.text('Your turn: tap a line'), findsOneWidget);
      await tester.tapAt(onLine(tester, 7));
      await settle(tester);
      expect((r.state['lines'] as List)[7], r.me.playerId);
      expect(find.textContaining('Waiting for'), findsOneWidget);
      await close(tester, r);
    });

    testWidgets('a tap in the middle of a box draws nothing', (tester) async {
      final r = await open(tester, const DotsBoxes());
      await myTurn(tester, r);
      final rect = tester.getRect(find.byKey(const ValueKey('dots-board')));
      final g = DotsGeometry(rect.width);
      // The centre of box (2, 2) is half a step from every side.
      final drawn = (r.state['lines'] as List).whereType<String>().length;
      await tester.tapAt(rect.topLeft + (g.dot(2, 2) + g.dot(3, 3)) / 2);
      await settle(tester);
      expect((r.state['lines'] as List).whereType<String>(), hasLength(drawn));
      await close(tester, r);
    });

    testWidgets('closing a box shows the score and keeps your turn', (
      tester,
    ) async {
      final r = await open(tester, const DotsBoxes());
      await myTurn(tester, r);
      final sides = DotsBoard.sides(0);
      // Host takes top and left; guest takes bottom; host closes with right.
      await tester.tapAt(onLine(tester, sides[0]));
      await settle(tester);
      r.guest.session!.sendAction({'line': sides[1]});
      await settle(tester);
      await tester.tapAt(onLine(tester, sides[2]));
      await settle(tester);
      r.guest.session!.sendAction({'line': 58});
      await settle(tester);
      await tester.tapAt(onLine(tester, sides[3]));
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 600));
      expect((r.state['boxes'] as List)[0], r.me.playerId);
      expect(r.state['turn'], r.me.playerId);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('score-You'))).data,
        '1',
      );
      await close(tester, r);
    });

    for (final size in [
      const Size(309, 327),
      const Size(400, 800),
      const Size(900, 500),
    ]) {
      testWidgets('fits ${size.width.toInt()}x${size.height.toInt()}', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final r = await open(tester, const DotsBoxes());
        expect(tester.takeException(), isNull);
        await close(tester, r);
      });
    }
  });

  group('Memory Match', () {
    /// Every card is on show for the first second (host time).
    Future<void> intoPlay(WidgetTester tester, PartyRoom r) async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1300)),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 400));
      expect(r.state['phase'], 'play');
    }

    Future<void> myTurn(WidgetTester tester, PartyRoom r) async {
      await intoPlay(tester, r);
      if (r.state['turn'] != r.me.playerId) {
        // Burn the guest's turn with two cards that cannot be flipped back
        // by anyone else; the host clock then hands the turn over.
        r.guest.session!.sendAction({'card': 22});
        r.guest.session!.sendAction({'card': 23});
        await settle(tester);
        if (r.state['peeking'] == true) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 1700)),
          );
          await tester.pump();
        }
      }
    }

    testWidgets('24 face-down cards; tapping one flips it', (tester) async {
      final r = await open(tester, const MemoryMatch());
      expect(find.byType(MemoryView), findsOneWidget);
      for (var i = 0; i < 24; i++) {
        expect(find.byKey(ValueKey('card-$i')), findsOneWidget);
      }
      await myTurn(tester, r);
      if (r.state['turn'] == r.me.playerId) {
        await tester.tap(find.byKey(const ValueKey('card-0')));
        await settle(tester);
        await tester.pump(const Duration(milliseconds: 400));
        expect((r.state['up'] as List), [0]);
        expect((r.state['cards'] as List)[0], greaterThanOrEqualTo(0));
      }
      await close(tester, r);
    });

    testWidgets('a wrong pair says so, then flips back by itself', (
      tester,
    ) async {
      final r = await open(tester, const MemoryMatch());
      await myTurn(tester, r);
      expect(r.state['turn'], r.me.playerId);
      // Try pairs until one misses (a lucky match just keeps the turn).
      var i = 0;
      while (r.state['peeking'] != true && i < 22) {
        await tester.tap(find.byKey(ValueKey('card-$i')));
        await settle(tester);
        await tester.tap(find.byKey(ValueKey('card-${i + 1}')));
        await settle(tester);
        i += 2;
      }
      expect(r.state['peeking'], isTrue);
      await tester.pump();
      expect(find.text('No match...'), findsOneWidget);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1700)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(r.state['peeking'], isFalse);
      expect(r.state['turn'], r.guest.playerId);
      expect(find.textContaining('Waiting for'), findsOneWidget);
      await close(tester, r);
    });

    testWidgets('all the cards start face up, then turn down after a second', (
      tester,
    ) async {
      final r = await open(tester, const MemoryMatch());
      expect(r.state['phase'], 'preview');
      expect(find.text('Memorise the cards!'), findsOneWidget);
      // Every picture is on show (an Icon per card).
      expect(
        (r.state['cards'] as List).where((c) => (c as int) >= 0),
        hasLength(24),
      );
      // Taps do nothing yet.
      await tester.tap(find.byKey(const ValueKey('card-0')));
      await settle(tester);
      expect((r.state['up'] as List), isEmpty);

      await intoPlay(tester, r);
      expect(find.text('Memorise the cards!'), findsNothing);
      expect(
        (r.state['cards'] as List).where((c) => (c as int) >= 0),
        isEmpty,
        reason: 'all turned down',
      );
      await close(tester, r);
    });

    testWidgets('the lobby picks easy, normal or hard', (tester) async {
      for (final (mode, count) in [(0, 16), (1, 24), (2, 36)]) {
        final r = await open(
          tester,
          const MemoryMatch(),
          options: {'mode': mode},
        );
        expect(
          find.byWidgetPredicate(
            (w) =>
                w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>).value.startsWith('card-'),
          ),
          findsNWidgets(count),
          reason: 'mode $mode',
        );
        await close(tester, r);
      }
    });

    testWidgets('the host sets the difficulty in the lobby; guests see it', (
      tester,
    ) async {
      late RoomHost host;
      late RoomClient me, guest;
      await tester.runAsync(() async {
        host = RoomHost(code: 'MEMLOB', games: const [MemoryMatch()]);
        final remote = LoopbackHostTransport();
        host.addTransport(remote);
        me = host.createLocalClient('Hosty');
        guest = RoomClient(remote.createClient(), name: 'Guesty');
        await me.connect();
        await guest.connect();
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: funzyTheme(),
          home: RoomScreen(controller: RoomController(me)),
        ),
      );
      await settle(tester);
      me.pickGame('memory');
      await settle(tester);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('mode-2')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Small · 16 cards'), findsOneWidget);
      expect(find.text('Medium · 24 cards'), findsOneWidget);
      expect(find.text('Large · 36 cards'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('mode-2')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('mode-2')));
      await settle(tester);
      expect(me.options['mode'], 2);
      expect(guest.options['mode'], 2);
      await tester.pump(const Duration(seconds: 1));
      await tester.runAsync(() async {
        await guest.leave();
        await me.leave();
        await host.close();
      });
    });

    testWidgets('a card that turns back down keeps showing its own picture', (
      tester,
    ) async {
      Widget tile(int face) => MaterialApp(
        theme: funzyTheme(),
        home: Scaffold(
          body: Center(
            child: MemoryCardTile(
              width: 80,
              height: 100,
              face: face,
              matched: false,
              onTap: null,
            ),
          ),
        ),
      );
      final star = memoryFaces[1].$1, heart = memoryFaces[0].$1;
      await tester.pumpWidget(tile(1)); // face up, a star
      await tester.pump(const Duration(seconds: 1));
      expect(find.byIcon(star), findsOneWidget);

      // The host stops sending the picture: -1. Mid-flip, it must still be
      // the star on screen, not a heart.
      await tester.pumpWidget(tile(-1));
      await tester.pump(const Duration(milliseconds: 40));
      expect(find.byIcon(heart), findsNothing);
      expect(find.byIcon(star), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byIcon(star), findsNothing, reason: 'turned down now');
      expect(find.text('?'), findsOneWidget);
    });

    for (final size in [
      const Size(309, 327),
      const Size(400, 800),
      const Size(900, 500),
    ]) {
      testWidgets('fits ${size.width.toInt()}x${size.height.toInt()}', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final r = await open(tester, const MemoryMatch());
        expect(tester.takeException(), isNull);
        await close(tester, r);
      });
    }

    for (final size in [
      const Size(309, 327),
      const Size(400, 800),
      const Size(900, 500),
    ]) {
      testWidgets(
        'hard (36 cards) fits ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final r = await open(
            tester,
            const MemoryMatch(),
            options: {'mode': 2},
          );
          expect(tester.takeException(), isNull);
          await intoPlay(tester, r);
          expect(tester.takeException(), isNull);
          await close(tester, r);
        },
      );
    }
  });

  group('Ludo', () {
    int seatOf(PartyRoom r, String id) => (r.state['seats'] as Map)[id] as int;

    Future<void> myTurn(WidgetTester tester, PartyRoom r) async {
      if (r.state['turn'] != r.me.playerId) {
        r.guest.session!.sendAction({'type': 'roll'});
        await settle(tester);
        if (r.state['phase'] == 'move') {
          // A choice of tokens: the guest has to pick before the turn passes.
          r.guest.session!.sendAction({
            'type': 'move',
            'token': (r.state['movable'] as List).first,
          });
          await settle(tester);
        }
        await advance(tester, 2000);
        await settle(tester);
      }
      expect(r.state['turn'], r.me.playerId);
    }

    testWidgets('roll the die, then pick one of two tokens', (tester) async {
      // Everyone has tokens on squares 5 and 9, and every roll is a 2.
      final r = await open(tester, _RiggedLudo([2, 2, 2, 2], [5, 9, -1, -1]));
      expect(find.byType(LudoView), findsOneWidget);
      await myTurn(tester, r);
      await advance(tester, 1000);
      expect(find.text('Your turn: tap the die'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('ludo-die')));
      await settle(tester);
      await advance(tester, 1000); // the die tumbles
      expect(r.state['phase'], 'move');
      expect(find.text('Tap a glowing token'), findsOneWidget);

      // Tap the second token (progress 9) on the board.
      final rect = tester.getRect(find.byKey(const ValueKey('ludo-board')));
      final spot = ludoTokenPosition(
        seatOf(r, r.me.playerId!),
        1,
        9,
        rect.width / 15,
      );
      await tester.tapAt(rect.topLeft + spot);
      await settle(tester);
      // The roll was already shown: the die must not tumble again.
      for (var i = 0; i < 20; i++) {
        expect(tester.widget<DieFace>(find.byType(DieFace)).face, 2);
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(((r.state['tokens'] as Map)[r.me.playerId] as List).cast<int>(), [
        5,
        11,
        -1,
        -1,
      ]);
      await advance(tester, 2000);
      await close(tester, r);
    });

    testWidgets('the die does nothing when it is not your turn', (
      tester,
    ) async {
      final r = await open(tester, _RiggedLudo([3, 3], [-1, -1, -1, -1]));
      await myTurn(tester, r);
      await tester.tap(find.byKey(const ValueKey('ludo-die')));
      await settle(tester);
      await advance(tester, 1000);
      // Rolled 3 with everyone in the yard: no move, the turn passes.
      expect(r.state['turn'], r.guest.playerId);
      final seq = r.state['seq'];
      await tester.tap(find.byKey(const ValueKey('ludo-die')));
      await settle(tester);
      expect(r.state['seq'], seq);
      await advance(tester, 2000);
      await close(tester, r);
    });

    for (final size in [
      const Size(309, 327),
      const Size(400, 800),
      const Size(900, 500),
    ]) {
      testWidgets('fits ${size.width.toInt()}x${size.height.toInt()}', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final r = await open(tester, const Ludo());
        expect(tester.takeException(), isNull);
        await close(tester, r);
      });
    }
  });
}
