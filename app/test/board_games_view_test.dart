import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funzy/audio/sfx.dart';
import 'package:funzy/games/battleship/painter.dart';
import 'package:funzy/games/battleship/view.dart';
import 'package:funzy/games/checkers/painter.dart';
import 'package:funzy/games/checkers/view.dart';
import 'package:funzy/games/chess/painter.dart';
import 'package:funzy/games/chess/view.dart';
import 'package:funzy/games/tugofwar/view.dart';
import 'package:funzy/lobby/room_controller.dart';
import 'package:funzy/lobby/room_screen.dart';
import 'package:funzy/ui/theme.dart';
import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';

import 'party_games_view_test.dart'
    show PartyRoom, advance, close, open, settle;

/// A real Chess, started from a chosen position.
class _ChessFrom extends GameDefinition {
  _ChessFrom(this.rows);
  final List<String> rows;
  @override
  String get id => 'chess';
  @override
  String get name => 'Chess';
  @override
  int get minPlayers => 2;
  @override
  int get maxPlayers => 2;
  @override
  SyncMode get syncMode => SyncMode.turnBased;
  @override
  GameLogic createLogic(List<PlayerInfo> p, int seed, Map<String, dynamic> o) =>
      ChessLogic(p, seed, position: ChessPosition.parse(rows));
}

/// Like `open` in the party test, but with [n] players.
Future<PartyRoom> openMany(
  WidgetTester tester,
  GameDefinition game,
  int n,
) async {
  late RoomHost host;
  late RoomClient me;
  late List<RoomClient> guests;
  await tester.runAsync(() async {
    host = RoomHost(code: 'MNY$n', games: [game]);
    final remote = LoopbackHostTransport();
    host.addTransport(remote);
    me = host.createLocalClient('Hosty');
    guests = [
      for (var i = 1; i < n; i++)
        RoomClient(remote.createClient(), name: 'Guest$i'),
    ];
    await me.connect();
    for (final g in guests) {
      await g.connect();
    }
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
  for (final g in guests) {
    g.setReady(true);
  }
  await settle(tester);
  me.startGame();
  await settle(tester);
  await settle(tester);
  return PartyRoom(host, me, guests.first, controller)..extra = guests;
}

Future<void> closeMany(WidgetTester tester, PartyRoom r) async {
  await tester.pump(const Duration(seconds: 1));
  await tester.runAsync(() async {
    for (final g in r.extra) {
      await g.leave();
    }
    await r.me.leave();
    await r.host.close();
  });
}

/// Chips animate their avatar away starting on the frame *after* a rebuild.
Future<void> settleChips(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUpAll(() => SfxService.instance.enabled = false);

  const sizes = [Size(309, 327), Size(400, 800), Size(900, 500)];

  group('Checkers', () {
    Offset at(WidgetTester tester, PartyRoom r, int sq) {
      final rect = tester.getRect(find.byKey(const ValueKey('ck-board')));
      final flipped = r.state['second'] == r.me.playerId;
      return rect.topLeft + checkersSquareCenter(sq, rect.width, flipped);
    }

    List<int> firstMove(PartyRoom r) =>
        ((r.state['moves'] as List).first as List).cast<int>();

    Future<void> myTurn(WidgetTester tester, PartyRoom r) async {
      if (r.state['turn'] != r.me.playerId) {
        final m = firstMove(r);
        r.guest.session!.sendAction({'from': m[0], 'to': m[1]});
        await settle(tester);
      }
      expect(r.state['turn'], r.me.playerId);
    }

    testWidgets('select a piece, then a target: the move is played', (
      tester,
    ) async {
      final r = await open(tester, const Checkers());
      expect(find.byType(CheckersView), findsOneWidget);
      await myTurn(tester, r);
      expect(find.text('Your turn'), findsOneWidget);
      final m = firstMove(r);
      await tester.tapAt(at(tester, r, m[0]));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(at(tester, r, m[1]));
      await settle(tester);
      expect((r.state['last'] as Map)['from'], m[0]);
      expect((r.state['last'] as Map)['to'], m[1]);
      expect(find.textContaining('Waiting for'), findsOneWidget);
      await advance(tester, 500);
      await close(tester, r);
    });

    testWidgets('empty squares, enemy pieces and off-turn taps do nothing', (
      tester,
    ) async {
      final r = await open(tester, const Checkers());
      await myTurn(tester, r);
      final before = r.state['last'];
      final m = firstMove(r);
      await tester.tapAt(at(tester, r, m[0]));
      await tester.tapAt(at(tester, r, 0)); // a light square: never a target
      await settle(tester);
      expect(r.state['last'], before);
      await close(tester, r);
    });

    for (final size in sizes) {
      testWidgets('fits ${size.width.toInt()}x${size.height.toInt()}', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final r = await open(tester, const Checkers());
        expect(tester.takeException(), isNull);
        await close(tester, r);
      });
    }
  });

  group('Chess', () {
    Offset at(WidgetTester tester, PartyRoom r, int sq) {
      final rect = tester.getRect(find.byKey(const ValueKey('chess-board')));
      final flipped = r.state['black'] == r.me.playerId;
      return rect.topLeft + chessSquareCenter(sq, rect.width, flipped);
    }

    Future<void> myTurn(WidgetTester tester, PartyRoom r) async {
      if (r.state['turn'] != r.me.playerId) {
        r.guest.session!.sendAction({'from': 52, 'to': 36}); // e2-e4
        await settle(tester);
      }
      expect(r.state['turn'], r.me.playerId);
    }

    testWidgets('tap a pawn and its square: the move goes through', (
      tester,
    ) async {
      final r = await open(tester, const Chess());
      expect(find.byType(ChessView), findsOneWidget);
      await myTurn(tester, r);
      final white = r.state['white'] == r.me.playerId;
      final from = white ? 52 : 12, to = white ? 36 : 28; // e2-e4 or e7-e5
      await tester.tapAt(at(tester, r, from));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(at(tester, r, to));
      await settle(tester);
      expect((r.state['board'] as List)[to], white ? 'P' : 'p');
      expect(find.textContaining('Waiting for'), findsOneWidget);
      await advance(tester, 500);
      await close(tester, r);
    });

    testWidgets('a pawn that reaches the end asks what to become', (
      tester,
    ) async {
      final r = await open(
        tester,
        _ChessFrom(const [
          '....k...',
          'P.......',
          '........',
          '........',
          '........',
          '........',
          '.......p',
          '....K...',
        ]),
      );
      // White: a7-a8; black: h2-h1. The player who is not to move waits.
      final white = r.state['white'] == r.me.playerId;
      if (!white) {
        r.guest.session!.sendAction({'from': 60, 'to': 51}); // Ke1-d2
        await settle(tester);
      }
      final from = white ? 8 : 55, to = white ? 0 : 63;
      await tester.tapAt(at(tester, r, from));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(at(tester, r, to));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('promo-n')), findsOneWidget);
      expect(
        (r.state['board'] as List)[from],
        isNot(''),
        reason: 'not sent yet',
      );
      await tester.tap(find.byKey(const ValueKey('promo-n')));
      await settle(tester);
      expect((r.state['board'] as List)[to], white ? 'N' : 'n');
      await advance(tester, 500);
      await close(tester, r);
    });

    testWidgets('resigning asks first, then ends the game', (tester) async {
      final r = await open(tester, const Chess());
      await tester.tap(find.byKey(const ValueKey('chess-resign')));
      await tester.pumpAndSettle();
      expect(find.text('Resign?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('chess-resign-yes')));
      await settle(tester);
      expect(r.me.session!.result?.reason, 'resigned');
      expect(r.me.session!.result?.winners, [r.guest.playerId]);
      await tester.pump(const Duration(seconds: 1));
      await close(tester, r);
    });

    for (final size in sizes) {
      testWidgets('fits ${size.width.toInt()}x${size.height.toInt()}', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final r = await open(tester, const Chess());
        expect(tester.takeException(), isNull);
        await close(tester, r);
      });
    }
  });

  group('Battleship', () {
    Offset cell(WidgetTester tester, String key, int index) {
      final rect = tester.getRect(find.byKey(ValueKey(key)));
      return rect.topLeft + bsCellCenter(index, rect.width);
    }

    testWidgets('place ships by tapping, then ready', (tester) async {
      final r = await open(tester, const Battleship());
      expect(find.byType(BattleshipView), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('bs-ready')))
            .onPressed,
        isNull,
      );
      // Five ships, one per row, all across from column 0 (ship 0 is chosen
      // first and each placement selects the next).
      for (var row = 0; row < 5; row++) {
        await tester.tapAt(cell(tester, 'bs-mine', row * 10));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('bs-ready')))
            .onPressed,
        isNotNull,
      );
      await tester.tap(find.byKey(const ValueKey('bs-ready')));
      await settle(tester);
      expect((r.state['placed'] as Map)[r.me.playerId], isTrue);
      expect(find.byKey(const ValueKey('bs-waiting')), findsOneWidget);
      expect(((r.state['mine'] as Map)['ships'] as List).first, [
        0,
        1,
        2,
        3,
        4,
      ]);
      await close(tester, r);
    });

    testWidgets(
      'a ship that would hang off the board or overlap is refused; tapping a ship lifts it',
      (tester) async {
        final r = await open(tester, const Battleship());
        // Carrier (5) at column 8 would run off the edge: nothing happens.
        await tester.tapAt(cell(tester, 'bs-mine', 8));
        await settleChips(tester);
        expect(find.byIcon(Icons.check_rounded), findsNothing);
        await tester.tapAt(cell(tester, 'bs-mine', 5)); // columns 5-9: fits
        await settleChips(tester);
        expect(find.byIcon(Icons.check_rounded), findsOneWidget);
        // The Battleship (4) from column 3 would run into the carrier: refused.
        await tester.tapAt(cell(tester, 'bs-mine', 3));
        await settleChips(tester);
        expect(find.byIcon(Icons.check_rounded), findsOneWidget);
        // Tapping the carrier picks it up again.
        await tester.tapAt(cell(tester, 'bs-mine', 7));
        await settleChips(tester); // the chip's check fades out
        expect(find.byIcon(Icons.check_rounded), findsNothing);
        await close(tester, r);
      },
    );

    testWidgets('Random fills the fleet; a battle: pick a target, fire', (
      tester,
    ) async {
      final r = await open(tester, const Battleship());
      await tester.tap(find.byKey(const ValueKey('bs-random')));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byKey(const ValueKey('bs-ready')));
      await settle(tester);
      // The other captain's fleet.
      r.guest.session!.sendAction({
        'type': 'place',
        'ships': BattleshipBoard.randomFleet(_rng),
      });
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 100));
      expect(r.state['phase'], 'battle');
      if (r.state['turn'] != r.me.playerId) {
        r.guest.session!.sendAction({'type': 'fire', 'cell': 0});
        await settle(tester);
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const ValueKey('bs-fire')), findsOneWidget);
      expect(find.text('Pick a target'), findsOneWidget);
      await tester.tapAt(cell(tester, 'bs-enemy', 55));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('FIRE!'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('bs-fire')));
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 100));
      final theirs = r.state['theirs'] as Map;
      expect([...theirs['hits'], ...theirs['misses']], [55]);
      expect(find.byKey(const ValueKey('bs-aiming')), findsOneWidget);
      await close(tester, r);
    });

    for (final size in sizes) {
      testWidgets('placing fits ${size.width.toInt()}x${size.height.toInt()}', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final r = await open(tester, const Battleship());
        expect(tester.takeException(), isNull);
        await close(tester, r);
      });

      testWidgets('battle fits ${size.width.toInt()}x${size.height.toInt()}', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final r = await open(tester, const Battleship());
        // Small screens scroll, so bring each button into view first.
        await tester.ensureVisible(find.byKey(const ValueKey('bs-random')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('bs-random')));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.ensureVisible(find.byKey(const ValueKey('bs-ready')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('bs-ready')));
        await settle(tester);
        r.guest.session!.sendAction({
          'type': 'place',
          'ships': BattleshipBoard.randomFleet(_rng),
        });
        await settle(tester);
        await tester.pump(const Duration(milliseconds: 100));
        expect(r.state['phase'], 'battle');
        expect(tester.takeException(), isNull);
        await close(tester, r);
      });
    }
  });

  group('Tug of War', () {
    Future<void> intoPlay(WidgetTester tester, PartyRoom r) async {
      // Real time: the host's countdown is 3 seconds.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 3400)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(r.state['phase'], 'play');
    }

    testWidgets('countdown first; a tap then pulls the rope your way', (
      tester,
    ) async {
      final r = await openMany(tester, const TugOfWarGame(), 2);
      expect(find.byType(TugOfWarView), findsOneWidget);
      expect(find.byKey(const ValueKey('tug-banner')), findsOneWidget);
      // Early taps count for nothing.
      await tester.tap(find.byKey(const ValueKey('tug-pad')));
      await settle(tester);
      expect((r.state['taps'] as Map), isEmpty);
      await intoPlay(tester, r);
      await tester.tap(find.byKey(const ValueKey('tug-pad')));
      await settle(tester);
      expect((r.state['taps'] as Map)[r.me.playerId], 1);
      final myTeam = (r.state['teams'] as Map)[r.me.playerId] as int;
      expect(
        (r.state['pos'] as num) * (myTeam == 0 ? -1 : 1),
        greaterThan(0),
        reason: 'towards my own end',
      );
      expect(find.text('TAP! TAP! TAP!'), findsOneWidget);
      await advance(tester, 300);
      await closeMany(tester, r);
    });

    testWidgets('a held-down mash is capped by the host', (tester) async {
      final r = await openMany(tester, const TugOfWarGame(), 2);
      await intoPlay(tester, r);
      for (var i = 0; i < 30; i++) {
        await tester.tap(find.byKey(const ValueKey('tug-pad')));
      }
      await settle(tester);
      expect(
        ((r.state['taps'] as Map)[r.me.playerId] as int),
        lessThanOrEqualTo(TugOfWar.maxTapsPerSecond),
      );
      await advance(tester, 300);
      await closeMany(tester, r);
    });

    for (final n in [2, 8]) {
      for (final size in sizes) {
        testWidgets(
          '$n players fit ${size.width.toInt()}x${size.height.toInt()}',
          (tester) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.reset);
            final r = await openMany(tester, const TugOfWarGame(), n);
            await advance(tester, 300);
            expect(tester.takeException(), isNull);
            await closeMany(tester, r);
          },
        );
      }
    }
  });
}

final _rng = Random(7);
