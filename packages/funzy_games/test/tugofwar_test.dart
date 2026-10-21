import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';
import 'package:test/test.dart';

List<PlayerInfo> people(int n) =>
    [for (var i = 0; i < n; i++) PlayerInfo(id: 'p$i', name: 'P$i')];

const ms = Duration(milliseconds: 1);
Duration secs(num s) => Duration(microseconds: (s * 1e6).round());

void main() {
  TugOfWarLogic newGame(int n, {int? rounds}) =>
      TugOfWarLogic(people(n), 3, roundsToWin: rounds);

  Map<String, dynamic> st(TugOfWarLogic g) => g.stateFor('p0');
  Map<String, int> teams(TugOfWarLogic g) =>
      (st(g)['teams'] as Map).cast<String, int>();
  List<String> team(TugOfWarLogic g, int t) => [
        for (final e in teams(g).entries)
          if (e.value == t) e.key
      ];
  void tap(TugOfWarLogic g, String id) => g.onAction(id, {'type': 'tap'});
  double pos(TugOfWarLogic g) => (st(g)['pos'] as num).toDouble();

  /// Plays the countdown out so taps count.
  TugOfWarLogic playing(int n, {int? rounds}) {
    final g = newGame(n, rounds: rounds);
    g.tick(secs(TugOfWar.firstCountdown + 0.05));
    expect(st(g)['phase'], 'play');
    return g;
  }

  /// [who] taps [n] times spread out so the rate limit never bites.
  void pull(TugOfWarLogic g, Iterable<String> who, int n) {
    for (var i = 0; i < n; i++) {
      for (final id in who) {
        if (g.result != null) return;
        tap(g, id);
      }
      g.tick(secs(0.2));
    }
  }

  test('teams alternate through a shuffled order, differing by at most one',
      () {
    for (var n = 2; n <= 8; n++) {
      final g = newGame(n);
      expect(team(g, 0).length - team(g, 1).length, anyOf(0, 1),
          reason: '$n players');
      expect(teams(g).length, n);
    }
  });

  test('a countdown first, and early taps are lost, not errors', () {
    final g = newGame(2);
    expect(st(g)['phase'], 'countdown');
    tap(g, 'p0');
    expect(pos(g), 0);
    g.tick(secs(2.9));
    expect(st(g)['phase'], 'countdown');
    g.tick(secs(0.2));
    expect(st(g)['phase'], 'play');
  });

  test('a tap pulls the rope towards your own side', () {
    final g = playing(2);
    tap(g, team(g, 0).first);
    expect(pos(g), lessThan(0));
    tap(g, team(g, 1).first);
    tap(g, team(g, 1).first);
    expect(pos(g), greaterThan(0));
  });

  test('a tap is worth pull / team size, so small teams pull as hard overall',
      () {
    // 5 players: teams of 3 and 2.
    final g = playing(5);
    final big = team(g, 0).length > team(g, 1).length ? 0 : 1;
    final bigN = team(g, big).length, smallN = team(g, 1 - big).length;
    expect([bigN, smallN], [3, 2]);
    // The small team's player moves the rope pull/2 to their side...
    tap(g, team(g, 1 - big).first);
    final towardsSmall = 1 - big == 0 ? -1 : 1;
    expect(pos(g), closeTo(towardsSmall * TugOfWar.pull / 2, 1e-9));
    // ...and a big-team player drags it back pull/3.
    tap(g, team(g, big).first);
    expect(pos(g),
        closeTo(towardsSmall * (TugOfWar.pull / 2 - TugOfWar.pull / 3), 1e-9));
  });

  test('taps beyond the per-second limit are ignored', () {
    final g = playing(2);
    final me = team(g, 0).first;
    for (var i = 0; i < 30; i++) {
      tap(g, me);
    }
    expect(
        pos(g).abs(),
        closeTo(TugOfWar.maxTapsPerSecond * TugOfWar.pull / team(g, 0).length,
            1e-9));
    g.tick(secs(1.1));
    tap(g, me);
    expect(
        pos(g).abs(),
        closeTo(
            (TugOfWar.maxTapsPerSecond + 1) * TugOfWar.pull / team(g, 0).length,
            1e-9),
        reason: 'the window rolls on');
  });

  test('pulling the rope over the line wins the round; new round resets', () {
    final g = playing(4, rounds: 2);
    final winners = team(g, 1);
    var guard = 0;
    while (st(g)['phase'] == 'play' && guard++ < 200) {
      pull(g, winners, 1);
    }
    var s = st(g);
    expect(s['phase'], 'end');
    expect(s['roundWinner'], 1);
    expect(s['wins'], [0, 1]);
    expect(g.result, isNull);
    g.tick(secs(TugOfWar.endSeconds + 0.1));
    s = st(g);
    expect(s['phase'], 'countdown');
    expect(s['round'], 2);
    expect(pos(g), 0);
    expect(s['taps'], isEmpty);
    g.tick(secs(TugOfWar.laterCountdown + 0.1));
    expect(st(g)['phase'], 'play');
  });

  test('the clock decides it by which side the rope is on', () {
    final g = playing(2);
    pull(g, team(g, 0), 2);
    g.tick(secs(TugOfWar.roundSeconds));
    expect(st(g)['phase'], 'end');
    expect(st(g)['roundWinner'], 0);
  });

  test('a dead-centre finish goes to whoever tapped more, else luck', () {
    var g = playing(2);
    g.tick(secs(TugOfWar.roundSeconds));
    expect(st(g)['roundWinner'], anyOf(0, 1),
        reason: 'nobody tapped: still decided');

    g = playing(3);
    // Team sizes 2 and 1. Team 0 (the bigger one if i % 2 == 0) taps twice,
    // the single player taps enough to pull back to dead centre.
    final big = team(g, 0).length > team(g, 1).length ? 0 : 1;
    final bigs = team(g, big), small = team(g, 1 - big).first;
    tap(g, bigs[0]);
    tap(g, bigs[1]);
    // Big team moved pull/2 * 2 = pull; the single player cancels with one tap.
    tap(g, small);
    expect(pos(g).abs(), lessThan(1e-9));
    g.tick(secs(TugOfWar.roundSeconds));
    expect(st(g)['roundWinner'], big, reason: 'more taps (2 vs 1)');
  });

  test('first to the target wins the match and the whole team takes the win',
      () {
    final g = playing(3, rounds: 1);
    final winners = team(g, 0);
    var guard = 0;
    while (g.result == null && guard++ < 200) {
      pull(g, winners, 1);
    }
    expect(g.result?.winners.toSet(), winners.toSet());
    expect(st(g)['phase'], 'over');
    expect(() => tap(g, winners.first), throwsA(isA<InvalidActionException>()));
  });

  test('rejects strangers and unknown actions', () {
    final g = playing(2);
    expect(() => g.onAction('nobody', {'type': 'tap'}),
        throwsA(isA<InvalidActionException>()));
    expect(() => g.onAction('p0', {'type': 'shoot'}),
        throwsA(isA<InvalidActionException>()));
  });

  test('a team losing its last player forfeits; a big team carries on', () {
    final g = playing(4);
    final t0 = team(g, 0), t1 = team(g, 1);
    g.onPlayerLeft(t0.first);
    expect(g.result, isNull, reason: 'one of two is still pulling');
    g.onPlayerLeft(t0.last);
    expect(g.result?.winners.toSet(), t1.toSet());
    expect(g.result?.reason, 'opponent_left');
  });

  test('state is a copy', () {
    final g = playing(2);
    (st(g)['wins'] as List)[0] = 9;
    expect((st(g)['wins'] as List)[0], 0);
  });
}
