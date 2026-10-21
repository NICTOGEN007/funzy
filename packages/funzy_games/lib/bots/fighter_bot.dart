import 'package:funzy_core/funzy_core.dart';

import '../fighter/moves.dart';
import '../fighter/styles.dart';
import 'realtime.dart';

typedef _Keys = ({bool l, bool r, bool d, bool b});

const _neutral = (l: false, r: false, d: false, b: false);

/// Funzy Fighters. It picks a fighter, then fights from what it can see: how
/// far away the other fighter is, what they are doing and how far into a
/// swing they are. It keeps its distance, pokes, blocks what it sees coming,
/// throws a guard it can't break, follows up combos and uses its special.
///
/// Easy reacts slowly and blocks only now and then; Medium blocks most things;
/// Hard reacts quickly, tries to parry (raising its guard just as a hit lands),
/// mixes in throws and finishes combos.
class FighterBot extends RealtimeBrain {
  FighterBot(super.difficulty, [super.random]);

  @override
  double get reaction => switch (difficulty) {
        Difficulty.easy => 0.30,
        Difficulty.medium => 0.15,
        Difficulty.hard => 0.06,
      };

  /// Seconds between the moves it starts, on average.
  double get _interval => switch (difficulty) {
        Difficulty.easy => 1.1,
        Difficulty.medium => 0.55,
        Difficulty.hard => 0.3,
      };

  double get _blocks => switch (difficulty) {
        Difficulty.easy => 0.3,
        Difficulty.medium => 0.65,
        Difficulty.hard => 0.92,
      };

  double get _parries => switch (difficulty) {
        Difficulty.easy => 0.0,
        Difficulty.medium => 0.0,
        Difficulty.hard => 0.6,
      };

  double get _throws => switch (difficulty) {
        Difficulty.easy => 0.0,
        Difficulty.medium => 0.35,
        Difficulty.hard => 0.8,
      };

  double get _combos => switch (difficulty) {
        Difficulty.easy => 0.3,
        Difficulty.medium => 0.65,
        Difficulty.hard => 0.95,
      };

  double get _specials => switch (difficulty) {
        Difficulty.easy => 0.2,
        Difficulty.medium => 0.5,
        Difficulty.hard => 0.8,
      };

  // What it has told the game so far, so it only sends changes.
  _Keys _sent = _neutral;
  final List<Map<String, dynamic>> _queue = [];

  // Choices made once per thing the other fighter does.
  String _foeKey = '';
  bool _blocking = false;
  bool _parrying = false;
  double _holdBlockUntil = -1;
  double _nextMoveAt = 0;
  String _chainedKey = '';
  int? _wantedFighter;
  bool _projectileSeen = false;
  bool _blockProjectile = false;

  @override
  void reset() {
    super.reset();
    _sent = _neutral;
    _queue.clear();
    _foeKey = '';
    _blocking = _parrying = false;
    _holdBlockUntil = -1;
    _nextMoveAt = 0;
    _chainedKey = '';
    _wantedFighter = null;
    _projectileSeen = _blockProjectile = false;
  }

  @override
  bool wantsToAct(Map<String, dynamic> state, String me) {
    final phase = state['phase'];
    if (phase == 'select') return true;
    if (phase == 'fight') return true;
    // Between rounds: let go of whatever is held.
    return _sent != _neutral || _queue.isNotEmpty;
  }

  Map<String, dynamic>? _send(_Keys keys) {
    if (keys == _sent) return null;
    _sent = keys;
    return {
      'type': 'input',
      'l': keys.l,
      'r': keys.r,
      'd': keys.d,
      'b': keys.b
    };
  }

  @override
  Map<String, dynamic>? decide(Map<String, dynamic> state, String me) {
    if (_queue.isNotEmpty) return _queue.removeAt(0);
    final phase = state['phase'];
    final fighters = (state['fighters'] as List).cast<Map>();
    final meIndex = state['me'] as int;
    final self = fighters[meIndex].cast<String, dynamic>();

    if (phase == 'select') return _select(self);
    if (phase != 'fight') return _send(_neutral);

    final foeNow = fighters[1 - meIndex].cast<String, dynamic>();
    final seen = delayed(state);
    final foe = ((seen['fighters'] as List)[1 - meIndex] as Map)
        .cast<String, dynamic>();
    final (keys, press) = _plan(state, meIndex, self, foe, foeNow);
    final changed = _send(keys);
    final out = <Map<String, dynamic>>[
      if (changed != null) changed,
      if (press != null) {'type': 'press', 'btn': press},
    ];
    if (out.isEmpty) return null;
    _queue.addAll(out.skip(1));
    return out.first;
  }

  // ---- choosing a fighter -------------------------------------------------

  Map<String, dynamic>? _select(Map<String, dynamic> self) {
    if (self['lk'] == true) return null;
    final want = _wantedFighter ??= random.nextInt(fighterStyles.length);
    if (self['st'] != want) {
      return {'type': 'pick', 'fighter': fighterStyles[want].id};
    }
    return {'type': 'lock'};
  }

  // ---- fighting -----------------------------------------------------------

  (_Keys, String?) _plan(
    Map<String, dynamic> state,
    int meIndex,
    Map<String, dynamic> self,
    Map<String, dynamic> foe,
    Map<String, dynamic> foeNow,
  ) {
    final t = (state['t'] as num).toDouble();
    final ss = self['s'] as String;
    final selfT = (self['t'] as num).toDouble();
    final sx = (self['x'] as num).toDouble();
    final dist = ((foe['x'] as num).toDouble() - sx).abs();
    final face = self['face'] as int;

    _Keys toward([bool d = false, bool b = false]) =>
        (l: face < 0, r: face > 0, d: d, b: b);
    _Keys away() => (l: face > 0, r: face < 0, d: false, b: false);

    // Mid-swing: nothing to hold, but maybe the next hit of a combo.
    if (ss == 'attack') {
      return (_neutral, _comboPress(t, selfT, self, foeNow));
    }
    // Reeling, falling or getting up: no control. In block stun keep the
    // guard up, or the next hit of a string gets through.
    if (const {'stun', 'launched', 'down', 'getup', 'land', 'ko'}
        .contains(ss)) {
      return (self['dk'] == true ? _sent : _neutral, null);
    }
    if (ss == 'dash') return (_sent, null);

    // ---- defence ----
    final guard = _defence(t, state, meIndex, sx, dist, foe);
    if (guard) return ((l: false, r: false, d: true, b: true), null);

    // ---- offence ----
    if (t < _nextMoveAt) {
      // Between moves: drift to a sensible distance.
      if (dist > 0.75) return (toward(), null);
      if (dist < 0.3) return (away(), null);
      return (_neutral, null);
    }

    final style = fighterStyles[self['st'] as int];
    final meter = (self['mt'] as num).toDouble();
    final special = fighterMoves[style.special]!;
    final foeY = (foeNow['y'] as num).toDouble();
    final foeState = foeNow['s'] as String;
    final guarded = foeState == 'block' || foeNow['dk'] == true;
    final foeMove = foeNow['m'] as String;
    final recovering = foeState == 'attack' &&
        foeMove.isNotEmpty &&
        (foeNow['t'] as num).toDouble() >
            fighterMoves[foeMove]!.startup + fighterMoves[foeMove]!.active;
    final open = const {'stun', 'down', 'getup', 'land'}.contains(foeState) ||
        recovering;

    String? press;
    _Keys keys = _neutral;

    final ready = meter >= style.specialCost &&
        !(special.speed > 0 && _fireballOut(state, meIndex));
    final fromRange = switch (special.id) {
      'shadowStrike' => dist >= 0.55 && dist <= 1.3,
      'shockwave' => dist >= 0.7 && dist <= 1.6,
      _ => dist >= 0.8 && dist <= 1.8,
    };

    if (ready && fromRange && chance(_specials)) {
      press = 'special';
    } else if (dist > 0.62) {
      // Close the gap; a dash across a wide one when it is Hard.
      if (difficulty == Difficulty.hard && dist > 1.2 && chance(0.04)) {
        _queue
          ..add(
              {'type': 'input', 'l': false, 'r': false, 'd': false, 'b': false})
          ..add(_dashKeys(face));
        _sent = (l: false, r: face > 0, d: false, b: false);
        return (toward(), null);
      }
      return (toward(), null);
    } else if (foeY > 0.12 && dist < 0.6) {
      // Someone in the air: an uppercut, down and punch.
      keys = (l: false, r: false, d: true, b: false);
      press = 'punch';
    } else if (guarded) {
      // A guard is broken by a throw, which needs to be very close.
      if (chance(_throws)) {
        if (dist > 0.26) return (toward(), null);
        press = 'grab';
      } else {
        press = 'kick';
      }
    } else if (open && dist <= 0.5) {
      press = chance(0.5) ? 'punch' : 'kick'; // punish: open to a combo
    } else if (dist <= 0.6) {
      final roll = random.nextDouble();
      if (difficulty == Difficulty.hard && roll < 0.12) {
        keys = (l: false, r: false, d: true, b: false);
        press = 'kick'; // a sweep
      } else if (roll < 0.55) {
        press = dist <= 0.46 ? 'punch' : 'kick';
      } else {
        press = 'kick';
      }
    } else {
      return (toward(), null);
    }

    _nextMoveAt = t + _interval * (0.7 + 0.6 * random.nextDouble());
    return (keys, press);
  }

  Map<String, dynamic> _dashKeys(int face) => {
        'type': 'input',
        'l': face < 0,
        'r': face > 0,
        'd': false,
        'b': false,
      };

  bool _fireballOut(Map<String, dynamic> state, int meIndex) =>
      (state['fireballs'] as List).any((b) => (b as Map)['o'] == meIndex);

  /// The press that carries a landed combo on, or null.
  String? _comboPress(
    double t,
    double selfT,
    Map<String, dynamic> self,
    Map<String, dynamic> foeNow,
  ) {
    final id = self['m'] as String;
    final move = fighterMoves[id];
    if (move == null || move.chain.isEmpty) return null;
    final key = '$id@${((t - selfT) * 50).round()}';
    if (key == _chainedKey) return null;
    final landed = foeNow['s'] == 'stun';
    final done = selfT >= move.startup + move.active && selfT < move.total;
    if (!landed || !done) return null;
    _chainedKey = key;
    if (!chance(_combos)) return null;
    return pick(move.chain.keys.toList());
  }

  /// Whether it should have its guard up right now.
  bool _defence(
    double t,
    Map<String, dynamic> state,
    int meIndex,
    double sx,
    double dist,
    Map<String, dynamic> foe,
  ) {
    // A shot coming at it.
    var incoming = false;
    for (final b in (state['fireballs'] as List).cast<Map>()) {
      if (b['o'] == meIndex) continue;
      final dir = b['dir'] as int;
      final away = ((b['x'] as num).toDouble() - sx) * dir;
      if (away < 0 && away > -0.9) incoming = true;
    }
    if (incoming && !_projectileSeen) _blockProjectile = chance(_blocks);
    _projectileSeen = incoming;
    if (incoming && _blockProjectile) return true;

    final foeState = foe['s'] as String;
    final id = foe['m'] as String;
    final move = fighterMoves[id];
    if (foeState != 'attack' || move == null || move.speed > 0 || move.grab) {
      return t < _holdBlockUntil;
    }
    final foeT = (foe['t'] as num).toDouble();
    final key = '$id@${((t - foeT) * 50).round()}';
    if (key != _foeKey) {
      _foeKey = key;
      _blocking = chance(_blocks);
      _parrying = chance(_parries);
    }
    final reach = move.reach + 0.1 + move.lunge * 0.15;
    final live = foeT < move.startup + move.active + 0.02;
    if (!_blocking || dist > reach || !live) return t < _holdBlockUntil;

    final toHit = move.startup - foeT;
    // A parry is a guard raised just before the blow; too early is a plain
    // block, so wait for the moment.
    if (_parrying && toHit > 0.1) return t < _holdBlockUntil;
    _holdBlockUntil = t + 0.15;
    return true;
  }
}
