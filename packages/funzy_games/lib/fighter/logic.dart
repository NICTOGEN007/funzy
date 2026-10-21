import 'dart:math';

import 'package:funzy_core/funzy_core.dart';

import 'moves.dart';

/// Stage geometry, shared with the painter. x runs left to right, y up from
/// the floor, in world units.
abstract final class FighterStage {
  static const width = 2.4;
  static const height = 1.35;
  static const bodyHalf = 0.11;
  static const standHeight = 0.62;
  static const crouchHeight = 0.38;
}

const _defaultRounds = 2;
const _step = 1 / 60;
const _maxHp = 100.0;
const _roundSeconds = 60.0;
const _introSeconds = 2.2;
const _koSeconds = 2.6;
const _specialCost = 50.0;
const _walkForward = 0.95;
const _walkBack = 0.75;
const _jumpSpeed = 3.0;
const _jumpDrift = 0.9;
const _gravity = 9.5;
const _bufferWindow = 0.18;
const _downSeconds = 0.55;
const _getupSeconds = 0.3;
const _landLag = 0.08;
const _fireballSpeed = 2.4;
const _minGap = 0.24; // closest two bodies may stand

class _Fighter {
  _Fighter(this.id, this.index);

  final String id;
  final int index;
  double x = 0, y = 0, vx = 0, vy = 0;
  int facing = 1;

  /// idle, walk, crouch, block, jump, attack, stun, launched, down, getup,
  /// land, ko
  String state = 'idle';
  double t = 0; // seconds spent in [state]
  double hp = _maxHp, meter = 0;
  int rounds = 0;

  // What the player is holding.
  bool l = false, r = false, d = false, b = false;
  final buffer = <({String btn, double at})>[];

  FighterMove? move;
  bool connected = false, hitDone = false, spawned = false, airAttacked = false;
  bool crouchBlock = false;
  String stunKind = 'hit'; // hit | block
  double stun = 0;
  double invuln = 0;
  int combo = 0; // hits taken in the current combo
  bool dead = false;

  bool get air => y > 0;
  bool get crouching =>
      state == 'crouch' ||
      ((state == 'block' || (state == 'stun' && stunKind == 'block')) &&
          crouchBlock);

  /// Can't be hit: knocked down, getting up, or just out of a knockdown.
  bool get untouchable =>
      invuln > 0 || const {'launched', 'down', 'getup', 'ko'}.contains(state);
}

class _Fireball {
  _Fireball(this.owner, this.x, this.y, this.dir);
  final _Fighter owner;
  double x;
  final double y;
  final int dir;
}

/// A two-player fighting game, run by the host. Players send what they are
/// holding (`input`) and the buttons they tap (`press`); the host does the
/// rest: movement, attack timing, hits, blocks, combos and rounds.
class FighterLogic extends GameLogic {
  FighterLogic(List<PlayerInfo> players, int seed,
      [Map<String, dynamic> options = const {}]) {
    final ids = seatOrder([for (final p in players) p.id], options['seats']);
    for (final (i, id) in ids.indexed) {
      _fighters.add(_Fighter(id, i));
    }
    final r = options['roundsToWin'];
    roundsToWin = r is int && r >= 1 && r <= 5 ? r : _defaultRounds;
    _resetRound();
  }

  late final int roundsToWin;
  final _fighters = <_Fighter>[];
  final _fireballs = <_Fireball>[];

  String _phase = 'intro'; // intro | fight | ko | over
  double _left = _introSeconds;
  double _clock = _roundSeconds;
  int _round = 1;
  int _roundWinner = -1; // -1: nobody (draw) or round still running
  double _time = 0;
  double _acc = 0;
  double _hitstop = 0;
  int _eventSeq = 0;
  final _events = <({
    int i,
    double at,
    String kind,
    double power,
    int who,
    double x,
    double y
  })>[];
  GameResult? _result;

  String get phase => _phase;
  int get round => _round;
  int get seatCount => _fighters.length;

  @override
  GameResult? get result => _result;

  /// Who stands where: the host's saved choice, then anyone missing in join order.
  static List<String> seatOrder(List<String> ids, Object? saved) {
    final out = <String>[];
    if (saved is List) {
      for (final id in saved) {
        if (id is String && ids.contains(id) && !out.contains(id)) out.add(id);
      }
    }
    for (final id in ids) {
      if (!out.contains(id)) out.add(id);
    }
    return out;
  }

  // ---- test and setup helpers ---------------------------------------------

  /// Puts both fighters at fixed spots (facing each other), for staging.
  void place(double x0, double x1) {
    _fighters[0]
      ..x = x0
      ..facing = 1;
    _fighters[1]
      ..x = x1
      ..facing = -1;
  }

  void setHp(int seat, double hp) => _fighters[seat].hp = hp;
  void setMeter(int seat, double meter) => _fighters[seat].meter = meter;

  void _resetRound() {
    _fireballs.clear();
    for (final f in _fighters) {
      f
        ..hp = _maxHp
        ..meter = 0
        ..y = 0
        ..vx = 0
        ..vy = 0
        ..state = 'idle'
        ..t = 0
        ..move = null
        ..combo = 0
        ..dead = false
        ..invuln = 0
        ..stun = 0
        ..l = false
        ..r = false
        ..d = false
        ..b = false;
      f.buffer.clear();
    }
    place(0.8, FighterStage.width - 0.8);
    _phase = 'intro';
    _left = _introSeconds;
    _clock = _roundSeconds;
    _roundWinner = -1;
  }

  // ---- input ---------------------------------------------------------------

  @override
  void onAction(String playerId, Map<String, dynamic> action) {
    final f = _fighters.where((f) => f.id == playerId).firstOrNull;
    if (f == null) throw const InvalidActionException('You are not playing');
    switch (action['type']) {
      case 'input':
        final l = action['l'],
            r = action['r'],
            d = action['d'],
            b = action['b'];
        if (l is! bool || r is! bool || d is! bool || b is! bool) {
          throw const InvalidActionException('Bad input');
        }
        f
          ..l = l
          ..r = r
          ..d = d
          ..b = b;
      case 'press':
        final btn = action['btn'];
        if (btn is! String ||
            !const {'punch', 'kick', 'jump', 'special'}.contains(btn)) {
          throw const InvalidActionException('Unknown button');
        }
        f.buffer.add((btn: btn, at: _time));
        if (f.buffer.length > 4) f.buffer.removeAt(0);
      default:
        throw const InvalidActionException('Unknown action');
    }
  }

  @override
  void onPlayerLeft(String playerId) {
    if (_result != null) return;
    final stayer = _fighters.where((f) => f.id != playerId).firstOrNull;
    _phase = 'over';
    _result = GameResult(
      winners: [if (stayer != null) stayer.id],
      reason: 'opponent_left',
    );
  }

  // ---- simulation ----------------------------------------------------------

  @override
  void tick(Duration dt) {
    _acc += min(dt.inMicroseconds / 1e6, 0.1);
    while (_acc >= _step && _result == null) {
      _advance(_step);
      _acc -= _step;
    }
  }

  void _advance(double h) {
    _time += h;
    if (_hitstop > 0) {
      _hitstop -= h; // a brief freeze on impact
      return;
    }
    switch (_phase) {
      case 'intro':
        _left -= h;
        if (_left <= 0) {
          _phase = 'fight';
          _event('fight', 1, -1, 0, 0);
        }
      case 'fight':
        _clock -= h;
      case 'ko':
        _left -= h;
        if (_left <= 0) {
          _afterRound();
          return;
        }
    }
    final fighting = _phase == 'fight';
    for (final f in _fighters) {
      _update(f, _fighters[1 - f.index], h, fighting);
    }
    _separate();
    _moveFireballs(h);
    if (fighting) _checkRoundEnd();
  }

  void _update(_Fighter f, _Fighter o, double h, bool fighting) {
    f.t += h;
    f.buffer.removeWhere((p) => _time - p.at > _bufferWindow);
    if (f.invuln > 0) f.invuln -= h;

    switch (f.state) {
      case 'idle' || 'walk' || 'crouch' || 'block':
        if (fighting) {
          _control(f);
        } else {
          _setState(f, 'idle');
          f.vx = 0;
        }
      case 'jump':
        if (fighting) _airControl(f);
      case 'attack':
        _attack(f, o);
      case 'stun':
        f.vx *= max(0, 1 - 8 * h);
        if (f.t >= f.stun) {
          _setState(f, 'idle');
          f.vx = 0;
          f.combo = 0;
        }
      case 'land':
        if (f.t >= _landLag) _setState(f, 'idle');
      case 'down':
        if (f.t >= _downSeconds) {
          _setState(f, 'getup');
          f.invuln = _getupSeconds;
        }
      case 'getup':
        if (f.t >= _getupSeconds) {
          _setState(f, 'idle');
          f.combo = 0;
        }
    }

    // Face the opponent whenever you are free to turn.
    if (!f.air && const {'idle', 'walk', 'crouch', 'block'}.contains(f.state)) {
      f.facing = o.x >= f.x ? 1 : -1;
    }

    if (f.air || f.vy > 0) f.vy -= _gravity * h;
    f.x += f.vx * h;
    f.y += f.vy * h;
    final minX = FighterStage.bodyHalf, maxX = FighterStage.width - minX;
    if (f.x < minX || f.x > maxX) {
      f.x = f.x.clamp(minX, maxX);
      if (f.state == 'launched') f.vx = 0;
    }
    if (f.y <= 0 &&
        f.vy <= 0 &&
        (f.y < 0 ||
            f.state == 'jump' ||
            f.state == 'launched' ||
            f.move?.air == true)) {
      _land(f);
    }
  }

  void _setState(_Fighter f, String state) {
    if (f.state == state) return;
    f.state = state;
    f.t = 0;
  }

  void _land(_Fighter f) {
    f.y = 0;
    f.vy = 0;
    switch (f.state) {
      case 'jump':
        f.vx = 0;
        _setState(f, 'idle');
        _event('land', 0.3, f.index, f.x, 0);
      case 'attack':
        f.vx = 0;
        f.move = null;
        _setState(f, 'land');
        _event('land', 0.3, f.index, f.x, 0);
      case 'launched':
        f.vx = 0;
        _setState(f, f.dead ? 'ko' : 'down');
        _event('land', 0.8, f.index, f.x, 0);
    }
  }

  // ---- control -------------------------------------------------------------

  /// Free on the ground: act on a buffered button, else follow the held keys.
  void _control(_Fighter f) {
    if (f.buffer.isNotEmpty) {
      final btn = f.buffer.removeAt(0).btn;
      switch (btn) {
        case 'jump' when !f.b:
          f.vy = _jumpSpeed;
          f.vx = ((f.r ? 1 : 0) - (f.l ? 1 : 0)) * _jumpDrift;
          f.airAttacked = false;
          _setState(f, 'jump');
          _event('jump', 0.3, f.index, f.x, 0);
          return;
        case 'punch' || 'kick':
          final punch = btn == 'punch';
          _start(f,
              f.d ? (punch ? 'uppercut' : 'sweep') : (punch ? 'jab' : 'kick'));
          return;
        case 'special'
            when f.meter >= _specialCost &&
                !_fireballs.any((b) => b.owner == f):
          f.meter -= _specialCost;
          _start(f, 'fireball');
          return;
      }
    }
    f.crouchBlock = f.b && f.d;
    if (f.b) {
      _setState(f, 'block');
      f.vx = 0;
    } else if (f.d) {
      _setState(f, 'crouch');
      f.vx = 0;
    } else if (f.l != f.r) {
      final dir = f.r ? 1 : -1;
      _setState(f, 'walk');
      f.vx = dir * (dir == f.facing ? _walkForward : _walkBack);
    } else {
      _setState(f, 'idle');
      f.vx = 0;
    }
  }

  void _airControl(_Fighter f) {
    if (f.buffer.isEmpty) return;
    final btn = f.buffer.removeAt(0).btn;
    if (f.airAttacked || (btn != 'punch' && btn != 'kick')) return;
    f.airAttacked = true;
    _start(f, btn == 'punch' ? 'airPunch' : 'airKick');
  }

  void _start(_Fighter f, String moveId) {
    final m = fighterMoves[moveId]!;
    f.move = m;
    f.connected = false;
    f.hitDone = false;
    f.spawned = false;
    f.t = 0;
    f.state = 'attack';
    if (!m.air) f.vx = 0;
    _event('swing', m.heavy ? 1 : 0.4, f.index, f.x, f.y);
  }

  void _attack(_Fighter f, _Fighter o) {
    final m = f.move;
    if (m == null) {
      _setState(f, 'idle');
      return;
    }
    if (!m.air) f.vx = f.t < m.startup + m.active ? f.facing * m.lunge : 0;

    if (m.id == 'fireball' && !f.spawned && f.t >= m.startup) {
      f.spawned = true;
      _fireballs.add(_Fireball(f, f.x + f.facing * 0.25, f.y + 0.3, f.facing));
      _event('fireball', 1, f.index, f.x, f.y + 0.3);
    }

    final inActive = f.t >= m.startup && f.t < m.startup + m.active;
    if (!f.hitDone && inActive && m.damage > 0) {
      if (_overlaps(f, o, m) && _applyHit(f, o, m)) {
        f.hitDone = true;
        f.connected = true;
      }
    }

    // Combo: after a hit (or block) land, the next button continues it.
    if (f.connected && f.t >= m.startup + m.active && m.chain.isNotEmpty) {
      for (final (i, p) in f.buffer.indexed) {
        final next = m.chain[p.btn];
        if (next != null) {
          f.buffer.removeAt(i);
          _start(f, next);
          return;
        }
      }
    }
    if (f.t >= m.total && !m.air) {
      f.move = null;
      f.vx = 0;
      _setState(f, 'idle');
    } else if (f.t >= m.total && m.air) {
      // Out of swing time while still airborne: carry on as a plain jump.
      f.move = null;
      _setState(f, 'jump');
    }
  }

  // ---- hits ----------------------------------------------------------------

  double _height(_Fighter v) =>
      v.crouching ? FighterStage.crouchHeight : FighterStage.standHeight;

  bool _overlaps(_Fighter a, _Fighter v, FighterMove m) {
    final x0 = a.x + a.facing * 0.04, x1 = a.x + a.facing * m.reach;
    if (max(x0, x1) < v.x - FighterStage.bodyHalf ||
        min(x0, x1) > v.x + FighterStage.bodyHalf) {
      return false;
    }
    return a.y + m.y1 >= v.y && a.y + m.y0 <= v.y + _height(v);
  }

  /// Resolves [m] landing on [v]. Returns false if the victim can't be hit
  /// right now (the swing keeps going). [owner] is the fighter who gets the
  /// credit; [fromFireball] skips the attacker-side pushback.
  bool _applyHit(_Fighter owner, _Fighter v, FighterMove m,
      {bool fromFireball = false}) {
    if (v.untouchable) return false;
    final dir = owner.x <= v.x ? 1 : -1;
    final blocking = !v.air &&
        (v.state == 'block' || (v.state == 'stun' && v.stunKind == 'block')) &&
        (m.level != HitLevel.low || v.crouchBlock);
    final hx = v.x - dir * FighterStage.bodyHalf;
    final hy = v.y + _height(v) * 0.7;

    if (blocking) {
      v
        ..state = 'stun'
        ..stunKind = 'block'
        ..stun = m.blockstun
        ..t = 0
        ..vx = dir * m.push * 8 * 0.8
        ..hp = max(1, v.hp - m.chip)
        ..meter = min(100, v.meter + 3);
      owner.meter = min(100, owner.meter + 2);
      if (!fromFireball) owner.x -= dir * m.push * 0.3;
      _event('block', min(1, m.damage / 12), v.index, hx, hy);
      _hitstop = 0.03;
      return true;
    }

    final scale = max(0.5, 1 - 0.1 * v.combo);
    final dmg = m.damage * scale;
    v.hp = max(0, v.hp - dmg);
    v.combo++;
    owner.meter = min(100, owner.meter + 8);
    v.meter = min(100, v.meter + 5);
    v
      ..move = null
      ..hitDone = false;
    v.buffer.clear();
    final lethal = v.hp <= 0;
    if (m.knockdown || v.air || lethal) {
      v
        ..state = 'launched'
        ..t = 0
        ..vy = lethal || m.heavy ? 2.4 : 2.0
        ..vx = dir * (lethal ? 1.6 : 1.3)
        ..dead = lethal;
    } else {
      v
        ..state = 'stun'
        ..stunKind = 'hit'
        ..stun = m.hitstun
        ..t = 0
        ..vx = dir * m.push * 8;
    }
    _event(lethal ? 'koHit' : 'hit', min(1, dmg / 12), v.index, hx, hy,
        heavy: m.heavy);
    _hitstop = lethal || m.knockdown ? 0.09 : 0.045;
    return true;
  }

  void _moveFireballs(double h) {
    for (final b in _fireballs.toList()) {
      b.x += b.dir * _fireballSpeed * h;
      final v = _fighters[1 - b.owner.index];
      final inBody = (b.x - v.x).abs() < FighterStage.bodyHalf + 0.07 &&
          b.y >= v.y &&
          b.y <= v.y + _height(v);
      if (inBody &&
          _applyHit(b.owner, v, fighterMoves['fireball']!,
              fromFireball: true)) {
        _fireballs.remove(b);
      } else if (b.x < -0.2 || b.x > FighterStage.width + 0.2) {
        _fireballs.remove(b);
      }
    }
    // Two fireballs meeting cancel each other out.
    if (_fireballs.length == 2 &&
        (_fireballs[0].x - _fireballs[1].x).abs() < 0.14) {
      _fireballs.clear();
    }
  }

  /// Bodies can't overlap on the ground; a cornered fighter pushes the other
  /// back instead of being squashed.
  void _separate() {
    final a = _fighters[0], b = _fighters[1];
    if (a.y >= 0.35 || b.y >= 0.35) return; // one is jumping over the other
    final dx = b.x - a.x;
    if (dx.abs() >= _minGap) return;
    final dir = dx == 0 ? (a.facing >= 0 ? 1 : -1) : dx.sign.toInt();
    final need = _minGap - dx.abs();
    final lo = FighterStage.bodyHalf, hi = FighterStage.width - lo;
    a.x = (a.x - dir * need / 2).clamp(lo, hi);
    b.x = (b.x + dir * need / 2).clamp(lo, hi);
    if ((b.x - a.x) * dir < _minGap) {
      final aAtWall = a.x <= lo + 1e-6 || a.x >= hi - 1e-6;
      if (aAtWall) {
        b.x = (a.x + dir * _minGap).clamp(lo, hi);
      } else {
        a.x = (b.x - dir * _minGap).clamp(lo, hi);
      }
    }
  }

  // ---- rounds --------------------------------------------------------------

  void _checkRoundEnd() {
    final a = _fighters[0], b = _fighters[1];
    final koA = a.hp <= 0, koB = b.hp <= 0;
    if (koA || koB) {
      _endRound(koA && koB ? -1 : (koA ? 1 : 0), 'ko');
    } else if (_clock <= 0) {
      _endRound(a.hp == b.hp ? -1 : (a.hp > b.hp ? 0 : 1), 'time');
    }
  }

  void _endRound(int winner, String how) {
    _phase = 'ko';
    _left = _koSeconds;
    _roundWinner = winner;
    if (winner >= 0) _fighters[winner].rounds++;
    _event(how == 'ko' ? 'ko' : 'time', 1, winner, 0, 0);
    for (final f in _fighters) {
      f.buffer.clear();
    }
  }

  void _afterRound() {
    final winner = _fighters.where((f) => f.rounds >= roundsToWin).firstOrNull;
    if (winner != null) {
      _phase = 'over';
      _result = GameResult(winners: [winner.id], reason: 'score');
      return;
    }
    _round++;
    _resetRound();
  }

  // ---- state ---------------------------------------------------------------

  void _event(String kind, double power, int who, double x, double y,
      {bool heavy = false}) {
    _events.add((
      i: ++_eventSeq,
      at: _time,
      kind: heavy ? '${kind}H' : kind,
      power: power,
      who: who,
      x: x,
      y: y,
    ));
  }

  double _r(double v) => (v * 1000).round() / 1000;

  @override
  Map<String, dynamic> stateFor(String playerId) {
    _events.removeWhere((e) => _time - e.at > 1.2);
    return {
      't': _r(_time),
      'me': _fighters.indexWhere((f) => f.id == playerId),
      'target': roundsToWin,
      'round': _round,
      'phase': _phase,
      'left': _r(_left),
      'clock': _r(max(0, _clock)),
      'roundWinner': _roundWinner,
      'fighters': [
        for (final f in _fighters)
          {
            'id': f.id,
            'x': _r(f.x),
            'y': _r(f.y),
            'vx': _r(f.vx),
            'vy': _r(f.vy),
            'face': f.facing,
            's': f.state,
            'm': f.move?.id ?? '',
            't': _r(f.t),
            'cr': f.crouching,
            'hp': _r(f.hp),
            'mt': _r(f.meter),
            'cb': f.combo,
            'rw': f.rounds,
            'dk': f.stunKind == 'block' && f.state == 'stun',
          },
      ],
      'fireballs': [
        for (final b in _fireballs)
          {'x': _r(b.x), 'y': _r(b.y), 'dir': b.dir, 'o': b.owner.index},
      ],
      'events': [
        for (final e in _events)
          {
            'i': e.i,
            'k': e.kind,
            'v': _r(e.power),
            'who': e.who,
            'x': _r(e.x),
            'y': _r(e.y),
          },
      ],
    };
  }
}
