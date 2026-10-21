import 'dart:math';

import 'package:funzy_core/funzy_core.dart';

import 'moves.dart';
import 'styles.dart';

/// Stage geometry, shared with the painter. x runs left to right, y up from
/// the floor, in world units.
abstract final class FighterStage {
  static const width = 2.4;
  static const height = 1.35;
  static const bodyHalf = 0.11;
  static const standHeight = 0.62;
  static const crouchHeight = 0.38;
}

/// Movement numbers the host simulates with and the client predicts with, so
/// the two agree.
abstract final class FighterTuning {
  static const walkForward = 0.95; // units per second
  static const walkBack = 0.75;
  static const jumpSpeed = 3.0;
  static const jumpDrift = 0.9;
  static const gravity = 9.5;
  static const minGap = 0.24; // closest two bodies may stand on the ground
}

const _defaultRounds = 2;
const _step = 1 / 60;
const _maxHp = 100.0;
const _roundSeconds = 60.0;
const _introSeconds = 2.2;
const _koHitstop = 0.3; // the game freezes on the knockout blow
const _selectSeconds = 15.0;
const _lockedCountdown = 0.8; // once both have chosen
const _koSeconds = 2.6;
const _walkForward = FighterTuning.walkForward;
const _walkBack = FighterTuning.walkBack;
const _jumpSpeed = FighterTuning.jumpSpeed;
const _jumpDrift = FighterTuning.jumpDrift;
const _gravity = FighterTuning.gravity;
const _bufferWindow = 0.18;
const _downSeconds = 0.55;
const _getupSeconds = 0.3;
const _landLag = 0.08;
const _minGap = FighterTuning.minGap;

// Dashes: double-tap a direction. Forward is quick and long, back is a little
// slower but can't be hit at the start. One more dash is allowed per jump.
const _doubleTap = 0.25;
const _dashForward = (time: 0.2, speed: 3.4);
const _dashBack = (time: 0.22, speed: 2.8);
const _airDash = (time: 0.2, speed: 3.0);
const _dashCooldown = 0.5;
const _dashCancelAt = 0.12; // from here a dash can turn into an attack
const _backDashInvuln = 0.1;

// Parry: block just before the hit lands. Mashing block closes the window.
const _parryWindow = 0.12;
const _parryLockout = 0.6;
const _parryStun = 0.5;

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

  // Who they are: chosen on the select screen.
  late int pick = index; // fighterStyles index, defaults differ by seat
  bool locked = false;
  FighterStyle style = fighterStyles[0];

  // What the player is holding.
  bool l = false, r = false, d = false, b = false;
  final buffer = <({String btn, double at})>[];

  FighterMove? move;
  bool connected = false, hitDone = false, spawned = false, airAttacked = false;
  bool crouchBlock = false;
  String stunKind = 'hit'; // hit | block | parried
  double stun = 0;
  double invuln = 0;
  int combo = 0; // hits taken in the current combo
  bool dead = false;

  // Dashing.
  double lastTapL = -9, lastTapR = -9;
  double dashCd = 0, dashTime = 0, dashSpeed = 0;
  int dashDir = 1;
  bool dashAir = false, airDashed = false;

  // Parrying: the window opens when block is raised and shuts quickly.
  double parryUntil = -1, parryLock = 0;

  bool get air => y > 0;
  bool get crouching =>
      state == 'crouch' ||
      ((state == 'block' || (state == 'stun' && stunKind == 'block')) &&
          crouchBlock);

  /// Can't be hit: knocked down, getting up, or just out of a knockdown.
  bool get untouchable =>
      invuln > 0 || const {'launched', 'down', 'getup', 'ko'}.contains(state);
}

/// A projectile special in flight (the name is from the first one).
class _Fireball {
  _Fireball(this.owner, this.x, this.y, this.dir, this.move);
  final _Fighter owner;
  final FighterMove move;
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
    if (options['select'] != false) {
      _phase = 'select';
      _left = _selectSeconds;
    }
  }

  late final int roundsToWin;
  final _fighters = <_Fighter>[];
  final _fireballs = <_Fireball>[];

  String _phase = 'intro'; // select | intro | fight | ko | over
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

  /// Gives [seat] a style straight away, for staging.
  void setStyle(int seat, String id) {
    final i = fighterStyleIndex(id);
    _fighters[seat]
      ..pick = i
      ..style = fighterStyles[i]
      ..hp = fighterStyles[i].hp;
  }

  void setMeter(int seat, double meter) => _fighters[seat].meter = meter;

  void _resetRound() {
    _fireballs.clear();
    for (final f in _fighters) {
      f
        ..hp = f.style.hp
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
        ..dashCd = 0
        ..dashAir = false
        ..airDashed = false
        ..parryUntil = -1
        ..parryLock = 0
        ..lastTapL = -9
        ..lastTapR = -9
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
      case 'pick':
        if (_phase != 'select') throw const InvalidActionException('Too late');
        final id = action['fighter'];
        final i = id is String ? fighterStyleIndex(id) : -1;
        if (i < 0) throw const InvalidActionException('Unknown fighter');
        if (f.locked) return;
        f.pick = i;
      case 'lock':
        if (_phase != 'select') throw const InvalidActionException('Too late');
        f.locked = true;
      case 'input':
        final l = action['l'],
            r = action['r'],
            d = action['d'],
            b = action['b'];
        if (l is! bool || r is! bool || d is! bool || b is! bool) {
          throw const InvalidActionException('Bad input');
        }
        // Tapping a direction twice quickly is a dash.
        if (l && !f.l) _tap(f, -1);
        if (r && !f.r) _tap(f, 1);
        f
          ..l = l
          ..r = r
          ..d = d
          ..b = b;
      case 'press':
        final btn = action['btn'];
        if (btn is! String ||
            !const {'punch', 'kick', 'jump', 'special', 'grab'}.contains(btn)) {
          throw const InvalidActionException('Unknown button');
        }
        f.buffer.add((btn: btn, at: _time));
        if (f.buffer.length > 4) f.buffer.removeAt(0);
      default:
        throw const InvalidActionException('Unknown action');
    }
  }

  void _tap(_Fighter f, int dir) {
    final last = dir < 0 ? f.lastTapL : f.lastTapR;
    if (_time - last <= _doubleTap) {
      f.buffer.add((btn: dir < 0 ? 'dashL' : 'dashR', at: _time));
      if (f.buffer.length > 4) f.buffer.removeAt(0);
      dir < 0 ? f.lastTapL = -9 : f.lastTapR = -9;
    } else {
      dir < 0 ? f.lastTapL = _time : f.lastTapR = _time;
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
      case 'select':
        _left -= h;
        if (_fighters.every((f) => f.locked)) {
          _left = min(_left, _lockedCountdown);
        }
        if (_left <= 0) _beginMatch();
        return;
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

  /// Choices are final: apply them and start the first round.
  void _beginMatch() {
    for (final f in _fighters) {
      f.style = fighterStyles[f.pick];
    }
    _resetRound();
  }

  void _update(_Fighter f, _Fighter o, double h, bool fighting) {
    f.t += h;
    f.buffer.removeWhere((p) => _time - p.at > _bufferWindow);
    if (f.invuln > 0) f.invuln -= h;
    if (f.dashCd > 0) f.dashCd -= h;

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
      case 'dash':
        f.vx = f.dashDir * f.dashSpeed;
        if (f.dashAir) f.vy = 0;
        if (f.t >= f.dashTime) {
          if (f.dashAir) {
            _setState(f, 'jump');
            f.vx = f.dashDir * 0.6;
          } else {
            _setState(f, 'idle');
            f.vx = 0;
          }
        } else if (fighting && !f.dashAir && f.t >= _dashCancelAt) {
          _actOnBuffer(f, dash: false);
        }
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

    final hovering = f.state == 'dash' && f.dashAir; // an air dash is level
    if ((f.air || f.vy > 0) && !hovering) f.vy -= _gravity * h;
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
    f.airDashed = false;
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

  /// Acts on the oldest buffered button. True if it started something.
  bool _actOnBuffer(_Fighter f, {bool dash = true}) {
    if (f.buffer.isEmpty) return false;
    final btn = f.buffer.removeAt(0).btn;
    switch (btn) {
      case 'jump' when !f.b:
        f.vy = _jumpSpeed * f.style.jump;
        f.vx = ((f.r ? 1 : 0) - (f.l ? 1 : 0)) * _jumpDrift * f.style.speed;
        f.airAttacked = false;
        f.airDashed = false;
        _setState(f, 'jump');
        _event('jump', 0.3, f.index, f.x, 0);
        return true;
      case 'punch' || 'kick':
        final punch = btn == 'punch';
        _start(
          f,
          f.d ? (punch ? 'uppercut' : 'sweep') : (punch ? 'jab' : 'kick'),
        );
        return true;
      case 'grab':
        _start(f, 'throw');
        return true;
      case 'special':
        final sm = fighterMoves[f.style.special]!;
        // One shot in the air at a time; melee specials have no such limit.
        if (f.meter < f.style.specialCost ||
            (sm.speed > 0 && _fireballs.any((b) => b.owner == f))) {
          return false;
        }
        f.meter -= f.style.specialCost;
        _start(f, sm.id);
        return true;
      case 'dashL' || 'dashR' when dash && f.dashCd <= 0:
        _startDash(f, btn == 'dashL' ? -1 : 1);
        return true;
    }
    return false;
  }

  void _startDash(_Fighter f, int dir, {bool air = false}) {
    final forward = dir == f.facing;
    final spec = air ? _airDash : (forward ? _dashForward : _dashBack);
    f
      ..state = 'dash'
      ..t = 0
      ..move = null
      ..dashDir = dir
      ..dashAir = air
      ..dashTime = spec.time
      ..dashSpeed = spec.speed * f.style.speed
      ..dashCd = _dashCooldown
      ..vx = dir * spec.speed * f.style.speed;
    if (air) {
      f
        ..vy = 0
        ..airDashed = true;
    } else if (!forward) {
      f.invuln = max(f.invuln, _backDashInvuln);
    }
    _event(air ? 'airDash' : 'dash', forward ? 1 : 0.5, f.index, f.x, f.y);
  }

  /// Free on the ground: act on a buffered button, else follow the held keys.
  void _control(_Fighter f) {
    if (_actOnBuffer(f)) return;
    f.crouchBlock = f.b && f.d;
    if (f.b) {
      if (f.state != 'block') {
        // Raising the guard opens a short parry window, unless the last raise
        // was recent (stops block-mashing from parrying everything).
        f.parryUntil = _time >= f.parryLock ? _time + _parryWindow : -1;
        f.parryLock = _time + _parryLockout;
      }
      _setState(f, 'block');
      f.vx = 0;
    } else if (f.d) {
      _setState(f, 'crouch');
      f.vx = 0;
    } else if (f.l != f.r) {
      final dir = f.r ? 1 : -1;
      _setState(f, 'walk');
      f.vx = dir * (dir == f.facing ? _walkForward : _walkBack) * f.style.speed;
    } else {
      _setState(f, 'idle');
      f.vx = 0;
    }
  }

  void _airControl(_Fighter f) {
    if (f.buffer.isEmpty) return;
    final btn = f.buffer.removeAt(0).btn;
    if ((btn == 'dashL' || btn == 'dashR') && !f.airDashed && f.dashCd <= 0) {
      _startDash(f, btn == 'dashL' ? -1 : 1, air: true);
      return;
    }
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
    _event(m.grab ? 'grab' : 'swing', m.heavy ? 1 : 0.4, f.index, f.x, f.y);
  }

  void _attack(_Fighter f, _Fighter o) {
    final m = f.move;
    if (m == null) {
      _setState(f, 'idle');
      return;
    }
    if (!m.air) f.vx = f.t < m.startup + m.active ? f.facing * m.lunge : 0;

    if (m.speed > 0 && !f.spawned && f.t >= m.startup) {
      f.spawned = true;
      _fireballs.add(
        _Fireball(f, f.x + f.facing * 0.25, f.y + m.projY, f.facing, m),
      );
      _event('fireball', 1, f.index, f.x, f.y + m.projY);
    }

    final inActive = f.t >= m.startup && f.t < m.startup + m.active;
    if (!f.hitDone && inActive && m.grab) {
      if (_tryGrab(f, o, m)) f.hitDone = true;
    } else if (!f.hitDone && inActive && m.damage > 0) {
      if (_overlaps(f, o, m) && _applyHit(f, o, m)) {
        f.hitDone = true;
        f.connected = true;
        // A parry leaves the attacker reeling; their swing is over.
        if (f.state != 'attack') return;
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

  /// Both on the ground and close enough, and the victim in a state a throw
  /// can take (not already being hit, knocked down or in the air).
  bool _tryGrab(_Fighter a, _Fighter v, FighterMove m) {
    final dx = (v.x - a.x) * a.facing;
    if (dx < 0 || dx > m.reach + FighterStage.bodyHalf) return false;
    if (a.air || v.air || (a.y - v.y).abs() > 0.1) return false;
    // Two throws at once cancel out and push the pair apart.
    final theirs = v.move;
    if (v.state == 'attack' &&
        theirs != null &&
        theirs.grab &&
        v.t < theirs.startup + theirs.active) {
      for (final (f, dir) in [(a, -a.facing), (v, -v.facing)]) {
        f
          ..move = null
          ..state = 'stun'
          ..stunKind = 'hit'
          ..stun = 0.25
          ..t = 0
          ..vx = dir * 1.4;
      }
      _event('grabClash', 1, a.index, (a.x + v.x) / 2, 0.4);
      _hitstop = 0.06;
      return true;
    }
    const grabbable = {'idle', 'walk', 'crouch', 'block', 'dash', 'attack'};
    if (v.untouchable || !grabbable.contains(v.state)) return false;
    _throw(a, v);
    return true;
  }

  void _throw(_Fighter a, _Fighter v) {
    final dir = a.facing;
    final dmg = a.style.throwDamage * max(0.5, 1 - 0.1 * v.combo);
    v.hp = max(0, v.hp - dmg);
    v.combo++;
    a.meter = min(100, a.meter + 10);
    v.meter = min(100, v.meter + 6);
    v
      ..move = null
      ..hitDone = false;
    v.buffer.clear();
    final lethal = v.hp <= 0;
    v
      ..state = 'launched'
      ..t = 0
      ..vy = lethal ? 2.6 : 2.2
      ..vx = dir * (lethal ? 1.5 : 1.0)
      ..dead = lethal;
    _event(lethal ? 'koHit' : 'throwHit', min(1, dmg / 12), v.index, v.x,
        v.y + 0.4,
        heavy: lethal);
    _hitstop = lethal ? _koHitstop : 0.1;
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

    if (blocking && v.state == 'block' && _time <= v.parryUntil) {
      // Parried: nothing gets through, the attacker is thrown off balance.
      v
        ..parryUntil = -1
        ..invuln = max(v.invuln, 0.08)
        ..meter = min(100, v.meter + 10);
      if (!fromFireball) {
        owner
          ..move = null
          ..state = 'stun'
          ..stunKind = 'parried'
          ..stun = _parryStun
          ..t = 0
          ..vx = -dir * 1.2;
        owner.buffer.clear();
      }
      _event('parry', 1, v.index, hx, hy);
      _hitstop = 0.12;
      return true;
    }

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
    final dmg = m.damage * scale * owner.style.damage;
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
    _hitstop = lethal ? _koHitstop : (m.knockdown ? 0.09 : 0.045);
    return true;
  }

  void _moveFireballs(double h) {
    for (final b in _fireballs.toList()) {
      b.x += b.dir * b.move.speed * h;
      final v = _fighters[1 - b.owner.index];
      final inBody =
          (b.x - v.x).abs() < FighterStage.bodyHalf + b.move.projHalf &&
              b.y >= v.y &&
              b.y <= v.y + _height(v);
      if (inBody && _applyHit(b.owner, v, b.move, fromFireball: true)) {
        _fireballs.remove(b);
      } else if (b.x < -0.2 || b.x > FighterStage.width + 0.2) {
        _fireballs.remove(b);
      }
    }
    // Two shots meeting at the same height cancel each other out.
    if (_fireballs.length == 2 &&
        (_fireballs[0].x - _fireballs[1].x).abs() < 0.14 &&
        (_fireballs[0].y - _fireballs[1].y).abs() < 0.2) {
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
            'st': f.pick, // style (final once the select phase is over)
            'mh': f.style.hp.round(),
            'lk': f.locked,
            'dk': f.stunKind == 'block' && f.state == 'stun',
          },
      ],
      'fireballs': [
        for (final b in _fireballs)
          {
            'x': _r(b.x),
            'y': _r(b.y),
            'dir': b.dir,
            'o': b.owner.index,
            'k': b.move.id,
          },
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
