import 'dart:async';
import 'dart:math';

import '../room/room_client.dart';
import '../transport/loopback.dart';

enum Difficulty {
  easy('Easy'),
  medium('Medium'),
  hard('Hard');

  const Difficulty(this.label);

  final String label;
}

/// The names bots play under, a few per difficulty so a table of bots isn't
/// all the same name.
String botName(Difficulty difficulty, int index) {
  const names = {
    Difficulty.easy: ['Pip', 'Bean', 'Dot', 'Fizz', 'Moss', 'Tilly', 'Bop'],
    Difficulty.medium: ['Nova', 'Echo', 'Rex', 'Juno', 'Sol', 'Kit', 'Zed'],
    Difficulty.hard: [
      'Titan',
      'Apex',
      'Vega',
      'Onyx',
      'Blitz',
      'Atlas',
      'Rune'
    ],
  };
  final list = names[difficulty]!;
  return list[index % list.length];
}

/// A bot's thinking for one game: given what its seat can see, what to do.
///
/// A brain only ever gets the state the host sends that seat (`stateFor`), the
/// same as a human player, so it can't cheat by looking at hidden cards or
/// ships. A brain may keep its own memory between calls (it is made fresh for
/// each game).
abstract class BotBrain {
  BotBrain(this.difficulty, [Random? random]) : random = random ?? Random();

  final Difficulty difficulty;
  final Random random;

  /// A new game (or a rematch) is starting: forget what you knew.
  void reset() {}

  /// Every snapshot the bot's seat gets, whether or not it is its turn, so a
  /// brain can learn from what it sees (the cards the other player flipped).
  void observe(Map<String, dynamic> state, String me) {}

  /// How often the driver asks this brain what to do. Realtime games need it
  /// often; turn-based ones barely do.
  Duration get pollInterval => const Duration(milliseconds: 100);

  /// Whether it is this bot's move in [state]. Cheap; called often.
  bool wantsToAct(Map<String, dynamic> state, String me) => state['turn'] == me;

  /// The action to send now. Null means nothing sensible to do yet.
  FutureOr<Map<String, dynamic>?> decide(Map<String, dynamic> state, String me);

  /// How long after acting before the host's answer can be trusted to have
  /// arrived. Games the host broadcasts on a clock (Memory) need longer than
  /// ones it answers straight away. With real thinking times this never
  /// matters; it keeps a bot with no thinking time from acting on a stale
  /// state.
  int get settleMs => 20;

  /// How long to seem to think before acting, so moves don't land instantly.
  Duration thinkTime(Map<String, dynamic> state) =>
      Duration(milliseconds: 450 + random.nextInt(650));

  /// True with probability [p].
  bool chance(double p) => random.nextDouble() < p;

  /// A uniformly random element of a non-empty [items].
  T pick<T>(List<T> items) => items[random.nextInt(items.length)];
}

/// Plays one seat through an ordinary [RoomClient], the way a person would:
/// waits its turn, thinks for a moment, sends an action.
class BotDriver {
  /// [pace] scales the thinking time (0 for tests: act at once).
  BotDriver(
    this.client,
    this.brain, {
    this.pace = 1.0,
    this.poll,
  });

  final RoomClient client;
  final BotBrain brain;
  final double pace;

  /// How often to look, or null for whatever the brain asks for.
  final Duration? poll;

  Timer? _timer;
  GameSession? _game;
  bool _busy = false;
  Duration? _thinkFor;
  DateTime? _turnSince;
  DateTime? _sentAt;

  void start() {
    _timer ??= Timer.periodic(poll ?? brain.pollInterval, (_) => _pump());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _pump() async {
    if (_busy) return;
    final session = client.session;
    final result = session?.result;
    final state = session?.latestState;
    if (session == null || state == null || result != null) {
      _turnSince = null;
      return;
    }
    if (!identical(session, _game)) {
      _game = session;
      brain.reset();
    }
    final me = session.localPlayerId;
    brain.observe(state, me);
    if (!brain.wantsToAct(state, me)) {
      _turnSince = null;
      return;
    }
    final now = DateTime.now();
    // Just acted: let the host's answer arrive before looking again.
    final sent = _sentAt;
    if (sent != null &&
        now.difference(sent) < Duration(milliseconds: brain.settleMs)) {
      return;
    }
    _turnSince ??= now;
    _thinkFor ??= brain.thinkTime(state) * pace;
    if (now.difference(_turnSince!) < _thinkFor!) return;

    _busy = true;
    try {
      final action = await brain.decide(state, me);
      // The game may have moved on while we were thinking.
      final latest = client.session;
      if (action == null || latest != session || latest?.result != null) {
        return;
      }
      session.sendAction(action);
      _sentAt = DateTime.now();
      _turnSince = null;
      _thinkFor = null;
    } finally {
      _busy = false;
    }
  }
}

/// A bot sitting in a room: its client and the driver that plays it.
class BotPlayer {
  BotPlayer._(this.client, this.driver);

  final RoomClient client;
  final BotDriver driver;

  /// Seats a bot in a room, reached over [link] (a loopback transport that
  /// has been added to the host). It readies up at once.
  static Future<BotPlayer> join(
    LoopbackHostTransport link, {
    required String name,
    required BotBrain brain,
    double pace = 1.0,
    Duration? poll,
  }) async {
    final client = RoomClient(link.createClient(), name: name);
    await client.connect();
    client.setReady(true);
    final player =
        BotPlayer._(client, BotDriver(client, brain, pace: pace, poll: poll));
    player.driver.start();
    return player;
  }

  Future<void> leave() async {
    driver.stop();
    await client.leave();
  }
}
