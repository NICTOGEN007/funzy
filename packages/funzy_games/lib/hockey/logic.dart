import 'dart:math';

import 'package:funzy_core/funzy_core.dart';

import 'seats.dart';

/// Table geometry, shared with the painter. Units are table widths: the
/// table is 1 wide and [height] tall, whatever the screen size.
abstract final class HockeyTable {
  static const width = 1.0;
  static const height = 1.8;
  static const puckRadius = 0.035;

  /// Doubles get smaller mallets and wider goals so four mallets still
  /// leave room for the puck.
  static double malletRadius(bool doubles) => doubles ? 0.055 : 0.065;
  static double goalWidth(bool doubles) => doubles ? 0.44 : 0.38;

  /// How fast a mallet chases the finger, so the screen can predict it.
  static const malletSpeed = 4.2;
}

const _defaultTarget = 7;
const _step = 1 / 120; // physics step; keeps a fast puck from skipping a mallet
const _wallBounce = 0.92;
const _malletBounce = 0.9;
const _drag = 0.35; // fraction of puck speed lost per second
const _maxPuckSpeed = 3.4;
const _countdownStart = 3.0;
const _countdownServe = 1.0;
const _goalPause = 1.6;
const _stuckSeconds = 6.0;
const _stuckSpeed = 0.04;
const _bumpSpeed = 1.0; // slower than this isn't worth a sound
const _bumpGap = 0.15; // seconds between bumps of one mallet

class _Mallet {
  _Mallet(this.id, this.seat, this.team, this.defender);
  final String id;
  final int seat;
  final int team;
  final bool defender;
  double x = 0, y = 0, vx = 0, vy = 0;
  double tx = 0, ty = 0; // where the player's finger is, in table coordinates
  bool atLimit = false; // pressed against the edge of its zone
  double lastBump = -1;
}

typedef _Zone = ({double x0, double x1, double y0, double y1});

/// Air hockey, run by the host. Team 0 defends the bottom goal and team 1 the
/// top one; everything inside is in those table coordinates, and
/// [stateFor] / [onAction] translate to and from each player's own view
/// (their goal at the bottom).
class HockeyLogic extends GameLogic {
  HockeyLogic(List<PlayerInfo> players, int seed,
      [Map<String, dynamic> options = const {}])
      : seats = HockeySeats.resolve(
            [for (final p in players) p.id], options['seats']) {
    final t = options['pointsToWin'];
    target = t is int && t >= 1 && t <= 21 ? t : _defaultTarget;
    _servingTeam = Random(seed).nextInt(2);
    for (final (seat, id) in seats.ids.indexed) {
      _mallets
          .add(_Mallet(id, seat, seats.teamOf(seat), seats.isDefender(seat)));
    }
    for (final m in _mallets) {
      _place(m);
    }
    _serve(_countdownStart);
  }

  final HockeySeats seats;
  late final int target;

  final _mallets = <_Mallet>[];
  final score = [0, 0];
  double _px = 0, _py = 0, _pvx = 0, _pvy = 0;
  String _phase = 'countdown'; // countdown | play | goal | over
  double _left = _countdownStart;
  int _servingTeam = 0;
  double _time = 0;
  double _acc = 0;
  double _still = 0;
  double _lastHit = -1;
  int _eventSeq = 0;
  final _events = <({
    int i,
    double at,
    String kind,
    double power,
    int team,
    double x,
    double y
  })>[];
  GameResult? _result;

  bool get doubles => seats.doubles;
  String get phase => _phase;
  double get phaseLeft => _left;
  ({double x, double y, double vx, double vy}) get puck =>
      (x: _px, y: _py, vx: _pvx, vy: _pvy);

  /// Drops the puck at a table position with a velocity, to stage a shot.
  void launchPuck(double x, double y, {double vx = 0, double vy = 0}) {
    _px = x;
    _py = y;
    _pvx = vx;
    _pvy = vy;
  }

  double get _mr => HockeyTable.malletRadius(doubles);
  static const _h = HockeyTable.height;

  @override
  GameResult? get result => _result;

  // ---- setup -------------------------------------------------------------

  void _place(_Mallet m) {
    // Written for team 0 (bottom), mirrored for team 1.
    final (double x, double y) = !doubles
        ? (0.5, _h - 0.25)
        : m.defender
            ? (0.7, _h - 0.2)
            : (0.3, _h / 2 + 0.25);
    m.x = m.tx = m.team == 0 ? x : 1 - x;
    m.y = m.ty = m.team == 0 ? y : _h - y;
  }

  /// Puts the puck in front of [_servingTeam] and starts a countdown.
  void _serve(double countdown) {
    _px = 0.5;
    _py = _servingTeam == 0 ? _h / 2 + 0.3 : _h / 2 - 0.3;
    _pvx = _pvy = 0;
    _phase = 'countdown';
    _left = countdown;
    _still = 0;
  }

  // ---- input -------------------------------------------------------------

  @override
  void onAction(String playerId, Map<String, dynamic> action) {
    final m = _malletOf(playerId);
    if (m == null) throw const InvalidActionException('You are not playing');
    if (action['type'] != 'move') {
      throw const InvalidActionException('Unknown action');
    }
    final x = action['x'], y = action['y'];
    if (x is! num || y is! num || !x.isFinite || !y.isFinite) {
      throw const InvalidActionException('Bad position');
    }
    // The player's own view has their goal at the bottom.
    final tx = m.team == 0 ? x.toDouble() : 1 - x.toDouble();
    final ty = m.team == 0 ? y.toDouble() : _h - y.toDouble();
    final z = _zone(m);
    m.tx = tx.clamp(z.x0, z.x1);
    m.ty = ty.clamp(z.y0, z.y1);
  }

  _Mallet? _malletOf(String id) {
    for (final m in _mallets) {
      if (m.id == id) return m;
    }
    return null;
  }

  /// Where [m] may go, in table coordinates. A defender and an attacker
  /// split their half with some overlap; alone, a player gets all of it.
  _Zone _zone(_Mallet m) {
    final r = _mr;
    var y0 = _h / 2 + r, y1 = _h - r;
    final hasMate =
        doubles && _mallets.where((o) => o.team == m.team).length > 1;
    if (hasMate) {
      if (m.defender) {
        y0 = _h * 0.66;
      } else {
        y1 = _h * 0.84;
      }
    }
    return m.team == 0
        ? (x0: r, x1: 1 - r, y0: y0, y1: y1)
        : (x0: r, x1: 1 - r, y0: _h - y1, y1: _h - y0);
  }

  @override
  void onPlayerLeft(String playerId) {
    _mallets.removeWhere((m) => m.id == playerId);
    if (_result != null) return;
    for (final team in [0, 1]) {
      if (_mallets.any((m) => m.team == team)) continue;
      _finish(1 - team, 'opponent_left');
      return;
    }
  }

  // ---- simulation --------------------------------------------------------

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
    for (final m in _mallets) {
      _moveMallet(m, h);
    }
    _separateMates();
    switch (_phase) {
      case 'countdown':
        _left -= h;
        if (_left <= 0) _phase = 'play';
      case 'goal':
        _left -= h;
        if (_left <= 0) _serve(_countdownServe);
      case 'play':
        _movePuck(h);
    }
  }

  void _moveMallet(_Mallet m, double h) {
    final dx = m.tx - m.x, dy = m.ty - m.y;
    final dist = sqrt(dx * dx + dy * dy);
    final reach = HockeyTable.malletSpeed * h;
    final ox = m.x, oy = m.y;
    final before = sqrt(m.vx * m.vx + m.vy * m.vy);
    if (dist <= reach) {
      m.x = m.tx;
      m.y = m.ty;
    } else {
      m.x += dx / dist * reach;
      m.y += dy / dist * reach;
    }
    m.vx = (m.x - ox) / h;
    m.vy = (m.y - oy) / h;

    // Slamming into the edge of its zone is worth a thud (once per arrival).
    final z = _zone(m);
    const eps = 1e-6;
    final atLimit = m.x <= z.x0 + eps ||
        m.x >= z.x1 - eps ||
        m.y <= z.y0 + eps ||
        m.y >= z.y1 - eps;
    if (atLimit &&
        !m.atLimit &&
        before > _bumpSpeed &&
        _time - m.lastBump > _bumpGap) {
      m.lastBump = _time;
      _event(
          'bump', min(1, before / HockeyTable.malletSpeed), m.team, m.x, m.y);
    }
    m.atLimit = atLimit;
  }

  /// Teammates share space in doubles but can't overlap.
  void _separateMates() {
    if (!doubles) return;
    for (var i = 0; i < _mallets.length; i++) {
      for (var j = i + 1; j < _mallets.length; j++) {
        final a = _mallets[i], b = _mallets[j];
        if (a.team != b.team) continue;
        var dx = b.x - a.x, dy = b.y - a.y;
        var d = sqrt(dx * dx + dy * dy);
        final touch = 2 * _mr;
        if (d >= touch) continue;
        if (d < 1e-9) {
          dx = 0;
          dy = a.team == 0 ? -1 : 1;
          d = 1;
        }
        final closing = -((b.vx - a.vx) * dx + (b.vy - a.vy) * dy) / d;
        if (closing > _bumpSpeed &&
            _time - a.lastBump > _bumpGap &&
            _time - b.lastBump > _bumpGap) {
          a.lastBump = b.lastBump = _time;
          _event('bump', min(1, closing / (2 * HockeyTable.malletSpeed)),
              a.team, (a.x + b.x) / 2, (a.y + b.y) / 2);
        }
        final push = (touch - d) / 2 / d;
        a.x -= dx * push;
        a.y -= dy * push;
        b.x += dx * push;
        b.y += dy * push;
        for (final m in [a, b]) {
          final z = _zone(m);
          m.x = m.x.clamp(z.x0, z.x1);
          m.y = m.y.clamp(z.y0, z.y1);
        }
      }
    }
  }

  void _movePuck(double h) {
    final slow = max(0.0, 1 - _drag * h);
    _pvx *= slow;
    _pvy *= slow;
    _px += _pvx * h;
    _py += _pvy * h;

    _wallsAndPosts();
    for (final m in _mallets) {
      _hitMallet(m);
    }
    _wallsAndPosts();
    // A puck jammed between a mallet and a wall pushes the mallet back
    // instead of being squeezed through it.
    for (final m in _mallets) {
      _pushMalletOut(m);
    }

    final speed = sqrt(_pvx * _pvx + _pvy * _pvy);
    if (speed > _maxPuckSpeed) {
      _pvx *= _maxPuckSpeed / speed;
      _pvy *= _maxPuckSpeed / speed;
    }

    if (_py < -HockeyTable.puckRadius) return _scored(0);
    if (_py > _h + HockeyTable.puckRadius) return _scored(1);

    _still = speed < _stuckSpeed ? _still + h : 0;
    if (_still > _stuckSeconds) {
      _servingTeam = _py > _h / 2 ? 0 : 1;
      _serve(_countdownServe);
    }
  }

  void _wallsAndPosts() {
    final r = HockeyTable.puckRadius;
    final half = HockeyTable.goalWidth(doubles) / 2;
    final left = 0.5 - half, right = 0.5 + half;

    if (_px < r) {
      _px = r;
      if (_pvx < 0) _bounceX();
    } else if (_px > 1 - r) {
      _px = 1 - r;
      if (_pvx > 0) _bounceX();
    }
    final outsideMouth = _px <= left || _px >= right;
    if (outsideMouth) {
      if (_py < r) {
        _py = r;
        if (_pvy < 0) _bounceY();
      } else if (_py > _h - r) {
        _py = _h - r;
        if (_pvy > 0) _bounceY();
      }
    } else {
      for (final px in [left, right]) {
        for (final py in [0.0, _h]) {
          final dx = _px - px, dy = _py - py;
          final d2 = dx * dx + dy * dy;
          if (d2 >= r * r || d2 == 0) continue;
          final d = sqrt(d2);
          final nx = dx / d, ny = dy / d;
          _px = px + nx * r;
          _py = py + ny * r;
          final vn = _pvx * nx + _pvy * ny;
          if (vn < 0) {
            _pvx -= (1 + _wallBounce) * vn * nx;
            _pvy -= (1 + _wallBounce) * vn * ny;
            _event('post', -vn / _maxPuckSpeed, -1, px, py);
          }
        }
      }
    }
  }

  void _bounceX() {
    _event('wall', _pvx.abs() / _maxPuckSpeed, -1, _px < 0.5 ? 0 : 1, _py);
    _pvx = -_pvx * _wallBounce;
  }

  void _bounceY() {
    _event('wall', _pvy.abs() / _maxPuckSpeed, -1, _px, _py < _h / 2 ? 0 : _h);
    _pvy = -_pvy * _wallBounce;
  }

  void _hitMallet(_Mallet m) {
    final reach = HockeyTable.puckRadius + _mr;
    var dx = _px - m.x, dy = _py - m.y;
    var d = sqrt(dx * dx + dy * dy);
    if (d >= reach) return;
    if (d < 1e-9) {
      dx = 0;
      dy = m.team == 0 ? -1 : 1;
      d = 1;
    }
    final nx = dx / d, ny = dy / d;
    _px = m.x + nx * reach;
    _py = m.y + ny * reach;
    final vn = (_pvx - m.vx) * nx + (_pvy - m.vy) * ny;
    if (vn >= 0) return; // already separating
    final j = -(1 + _malletBounce) * vn;
    _pvx += j * nx;
    _pvy += j * ny;
    if (_time - _lastHit > 0.08) {
      _event('hit', min(1, -vn / _maxPuckSpeed), m.team, m.x + nx * _mr,
          m.y + ny * _mr);
    }
    _lastHit = _time;
  }

  void _pushMalletOut(_Mallet m) {
    final reach = HockeyTable.puckRadius + _mr;
    final dx = _px - m.x, dy = _py - m.y;
    final d = sqrt(dx * dx + dy * dy);
    if (d >= reach - 1e-6 || d < 1e-9) return;
    final z = _zone(m);
    m.x = (_px - dx / d * reach).clamp(z.x0, z.x1);
    m.y = (_py - dy / d * reach).clamp(z.y0, z.y1);
    m.tx = m.x;
    m.ty = m.y;
  }

  void _scored(int team) {
    score[team]++;
    _event('goal', 1, team, _px.clamp(0.0, 1.0), team == 0 ? 0 : _h);
    _servingTeam = 1 - team;
    _pvx = _pvy = 0;
    if (score[team] >= target) {
      _finish(team, 'score');
    } else {
      _phase = 'goal';
      _left = _goalPause;
    }
  }

  void _finish(int team, String reason) {
    _phase = 'over';
    _left = 0;
    _result = GameResult(winners: [
      for (final m in _mallets)
        if (m.team == team) m.id
    ], reason: reason);
  }

  /// Records something the screens should react to (a sound, a spark). [x, y]
  /// is where it happened, in table coordinates. Kinds: `hit` (puck on
  /// mallet), `wall` (puck on a rail), `post` (puck on a goal post), `bump`
  /// (a mallet hitting its limit or a team-mate) and `goal`.
  void _event(String kind, double power, int team, double x, double y) {
    _events.add((
      i: ++_eventSeq,
      at: _time,
      kind: kind,
      power: power,
      team: team,
      x: x,
      y: y
    ));
  }

  // ---- state -------------------------------------------------------------

  double _r(double v) => (v * 10000).round() / 10000;

  /// [playerId]'s view: their goal at the bottom, everything flipped if they
  /// are on team 1. Only the numbers move; the team stays the global one.
  @override
  Map<String, dynamic> stateFor(String playerId) {
    final me = _malletOf(playerId);
    final seat = seats.seatOf(playerId);
    final myTeam = me?.team ?? (seat >= 0 ? seats.teamOf(seat) : 0);
    final flip = myTeam == 1;
    double fx(double x) => _r(flip ? 1 - x : x);
    double fy(double y) => _r(flip ? _h - y : y);
    double fv(double v) => _r(flip ? -v : v);

    _events.removeWhere((e) => _time - e.at > 1.2);
    // Where this player's mallet may go, so their screen can predict it.
    List<double>? zone;
    if (me != null) {
      final z = _zone(me);
      zone = flip
          ? [_r(1 - z.x1), _r(1 - z.x0), _r(_h - z.y1), _r(_h - z.y0)]
          : [_r(z.x0), _r(z.x1), _r(z.y0), _r(z.y1)];
    }
    return {
      't': _r(_time),
      'doubles': doubles,
      'myTeam': myTeam,
      'zone': zone,
      'target': target,
      'score': score,
      'phase': _phase,
      'left': _r(_left),
      'serving': _servingTeam,
      'puck': [fx(_px), fy(_py), fv(_pvx), fv(_pvy)],
      'mallets': [
        for (final m in _mallets)
          {
            'id': m.id,
            'team': m.team,
            'p': [fx(m.x), fy(m.y), fv(m.vx), fv(m.vy)],
          }
      ],
      'events': [
        for (final e in _events)
          {
            'i': e.i,
            'k': e.kind,
            'v': _r(e.power),
            'team': e.team,
            'x': fx(e.x),
            'y': fy(e.y),
          }
      ],
    };
  }
}
