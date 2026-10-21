import 'dart:math';

import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';
import 'package:test/test.dart';

Future<void> until(
  bool Function() cond, {
  String? what,
  Duration within = const Duration(seconds: 10),
}) async {
  final end = DateTime.now().add(within);
  while (!cond()) {
    if (DateTime.now().isAfter(end)) {
      fail('timed out waiting for ${what ?? 'condition'}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

/// A room where the host's own seat and [others] bots are all played by bots,
/// through the same client path a person uses.
Future<(RoomHost, RoomClient, List<BotPlayer>)> botRoom(
  GameDefinition game,
  String gameId,
  int others, {
  Map<String, dynamic> options = const {},
  Duration? poll = const Duration(milliseconds: 2),
  Difficulty hostLevel = Difficulty.medium,
}) async {
  final host = RoomHost(code: 'BOT${game.id.length}$others', games: [game]);
  final link = LoopbackHostTransport();
  host.addTransport(link);
  final me = host.createLocalClient('Me');
  await me.connect();
  final myBot = BotDriver(
    me,
    createBot(gameId, hostLevel, Random(1))!,
    pace: 0,
    poll: poll,
  )..start();
  addTearDown(myBot.stop);
  final bots = <BotPlayer>[];
  for (var i = 0; i < others; i++) {
    bots.add(
      await BotPlayer.join(
        link,
        name: botName(Difficulty.hard, i),
        brain: createBot(gameId, Difficulty.hard, Random(i + 5))!,
        pace: 0,
        poll: poll,
      ),
    );
  }
  await until(() => me.players.length == others + 1, what: 'bots joined');
  me.pickGame(game.id);
  if (options.isNotEmpty) me.setOptions(options);
  await until(() => me.players.every((p) => p.isHost || p.ready));
  return (host, me, bots);
}

void main() {
  test('bots ready up, play a full game through a room, and rematch', () async {
    final (host, me, bots) = await botRoom(const TicTacToe(), 'tictactoe', 1);
    me.startGame();
    await until(() => me.session?.result != null, what: 'first game over');
    final first = me.session;

    // The host may rematch; the bots (and the host's own bot) play again.
    me.rematch();
    await until(
      () => me.session != first && me.session?.result != null,
      what: 'rematch over',
    );
    expect(me.lastError, isNull);
    expect(bots.single.client.lastError, isNull);

    for (final b in bots) {
      await b.leave();
    }
    await me.leave();
    await host.close();
  });

  test('a four-seat Ludo table of bots reaches a winner', () async {
    final (host, me, bots) = await botRoom(const Ludo(), 'ludo', 3);
    me.startGame();
    await until(
      () => me.session?.result != null,
      what: 'ludo finished',
      within: const Duration(seconds: 30),
    );
    expect(me.session!.result!.winners, hasLength(1));
    for (final b in bots) {
      await b.leave();
    }
    await me.leave();
    await host.close();
  });

  test('Memory bots play on the host clock, peeks and all', () async {
    final (host, me, bots) = await botRoom(
      const MemoryMatch(),
      'memory',
      1,
      options: {'mode': 0}, // the small board
    );
    me.startGame();
    await until(
      () => me.session?.result != null,
      what: 'memory finished',
      within: const Duration(seconds: 90),
    );
    expect(me.lastError, isNull);
    for (final b in bots) {
      await b.leave();
    }
    await me.leave();
    await host.close();
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('Battleship bots place their fleets and fight it out', () async {
    final (host, me, bots) = await botRoom(
      const Battleship(),
      'battleship',
      1,
    );
    me.startGame();
    await until(
      () => me.session?.result != null,
      what: 'battleship finished',
      within: const Duration(seconds: 30),
    );
    expect(me.lastError, isNull);
    expect(bots.single.client.lastError, isNull);
    for (final b in bots) {
      await b.leave();
    }
    await me.leave();
    await host.close();
  });

  test('Hockey bots play to a goal on the host clock', () async {
    final (host, me, bots) = await botRoom(
      const GlowHockey(),
      'hockey',
      1,
      options: {'pointsToWin': 1},
      poll: null, // the brains' own rate, as in the app
      hostLevel: Difficulty.easy, // an even match is a very long rally
    );
    me.startGame();
    await until(
      () => me.session?.result != null,
      what: 'hockey finished',
      within: const Duration(seconds: 120),
    );
    expect(me.lastError, isNull);
    expect(bots.single.client.lastError, isNull);
    for (final b in bots) {
      await b.leave();
    }
    await me.leave();
    await host.close();
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('Fighters bots choose, lock in and fight through a room', () async {
    final (host, me, bots) = await botRoom(
      const Fighters(),
      'fighters',
      1,
      options: {'roundsToWin': 1},
      poll: null,
    );
    me.startGame();
    await until(
      () => me.session?.latestState?['phase'] == 'fight',
      what: 'past the select screen',
      within: const Duration(seconds: 30),
    );
    await until(
      () => me.session?.result != null,
      what: 'fighters finished',
      within: const Duration(seconds: 150),
    );
    expect(me.lastError, isNull);
    expect(bots.single.client.lastError, isNull);
    for (final b in bots) {
      await b.leave();
    }
    await me.leave();
    await host.close();
  }, timeout: const Timeout(Duration(minutes: 4)));
}
