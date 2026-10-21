import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';

import '../../audio/sfx.dart';
import '../../ui/theme.dart';
import '../shared/player_chip.dart';
import '../shared/state_builder.dart';
import '../snakesladders/die.dart';
import 'painter.dart';

/// How long the die tumbles before the result shows and tokens move.
const _tumble = Duration(milliseconds: 650);

/// Steps per second a token hops along the board.
const _hopRate = 4.0;

class LudoView extends StatelessWidget {
  const LudoView({super.key, required this.session});

  final GameSession session;

  @override
  Widget build(BuildContext context) => GameStateBuilder(
    session: session,
    builder: (context, state, _) => _LudoBody(session: session, state: state),
  );
}

class _LudoBody extends StatefulWidget {
  const _LudoBody({required this.session, required this.state});

  final GameSession session;
  final Map<String, dynamic> state;

  @override
  State<_LudoBody> createState() => _LudoBodyState();
}

class _LudoBodyState extends State<_LudoBody> with TickerProviderStateMixin {
  late Map<String, dynamic> _shown; // what is on screen right now
  late Map<int, List<double>> _rels; // token progress as drawn, by seat
  late final Ticker _ticker = createTicker(_frame);
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();
  Duration _lastFrame = Duration.zero;
  Timer? _apply;
  Timer? _shake;
  bool _tumbling = false;
  int? _face;
  final _rng = math.Random();

  GameSession get _session => widget.session;
  SfxService get _sfx => SfxService.instance;
  String get _me => _session.localPlayerId;

  @override
  void initState() {
    super.initState();
    _shown = widget.state;
    _rels = {
      for (final e in _targets(_shown).entries)
        e.key: [for (final r in e.value) r.toDouble()],
    };
    _face = (_shown['last'] as Map?)?['die'] as int?;
    _ticker.start();
    if (_shown['turn'] == _me && _shown['seq'] == 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _sfx.play(Sfx.turn));
    }
  }

  @override
  void didUpdateWidget(_LudoBody old) {
    super.didUpdateWidget(old);
    final next = widget.state;
    if (next['seq'] == _shown['seq']) {
      setState(() => _shown = next); // same roll, e.g. someone left
      return;
    }
    if (_apply != null) return; // the pending timer picks up the newest
    final last = next['last'] as Map?;
    if (last?['kind'] == 'move' && last?['auto'] == false) {
      _land(); // the roll was already shown; just hop the chosen token
      return;
    }
    _startTumble();
    _apply = Timer(
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : _tumble,
      _land,
    );
  }

  void _startTumble() {
    _tumbling = true;
    _sfx.play(Sfx.roll);
    _shake?.cancel();
    _shake = Timer.periodic(const Duration(milliseconds: 80), (_) {
      if (mounted) setState(() => _face = _rng.nextInt(6) + 1);
    });
  }

  void _land() {
    _apply = null;
    _shake?.cancel();
    if (!mounted) return;
    final next = widget.state;
    final last = next['last'] as Map?;
    setState(() {
      _tumbling = false;
      _shown = next;
      _face = last?['die'] as int?;
      // Tokens that were sent home jump straight back; the rest hop.
      final targets = _targets(next);
      _rels.removeWhere((seat, _) => !targets.containsKey(seat));
      for (final e in targets.entries) {
        final shown = _rels.putIfAbsent(
          e.key,
          () => [for (final r in e.value) r.toDouble()],
        );
        for (var t = 0; t < e.value.length; t++) {
          if (shown[t] > e.value[t]) shown[t] = e.value[t].toDouble();
        }
      }
    });
    if (last == null) return;
    final captured = (last['captured'] as List?) ?? const [];
    if (captured.isNotEmpty) {
      Future<void>.delayed(
        const Duration(milliseconds: 350),
        () => _sfx.play(Sfx.crash),
      );
      HapticFeedback.mediumImpact();
    }
    if (last['to'] == LudoBoard.home) {
      Future<void>.delayed(
        const Duration(milliseconds: 500),
        () => _sfx.play(Sfx.ladder),
      );
    }
    if (next['turn'] == null) {
      Future<void>.delayed(
        const Duration(milliseconds: 600),
        () => _sfx.play(
          next['turn'] == null && _iWon(next) ? Sfx.win : Sfx.blocked,
        ),
      );
    } else if (next['turn'] == _me) {
      Future<void>.delayed(
        const Duration(milliseconds: 700),
        () => _sfx.play(Sfx.turn),
      );
    }
  }

  bool _iWon(Map<String, dynamic> s) =>
      _session.result?.winners.contains(_me) ?? false;

  Map<int, List<int>> _targets(Map<String, dynamic> s) {
    final seats = (s['seats'] as Map).cast<String, int>();
    final tokens = s['tokens'] as Map;
    return {
      for (final e in seats.entries)
        e.value: (tokens[e.key] as List).cast<int>(),
    };
  }

  void _frame(Duration elapsed) {
    final dt = math.min(0.05, (elapsed - _lastFrame).inMicroseconds / 1e6);
    _lastFrame = elapsed;
    if (_tumbling) return;
    final targets = _targets(_shown);
    var moved = false;
    for (final e in targets.entries) {
      final shown = _rels[e.key];
      if (shown == null) continue;
      for (var t = 0; t < shown.length; t++) {
        final goal = e.value[t].toDouble();
        if (shown[t] >= goal) continue;
        final before = shown[t];
        shown[t] = math.min(goal, shown[t] + _hopRate * dt);
        moved = true;
        if (shown[t].floor() != before.floor() || shown[t] == goal) {
          _sfx.play(Sfx.step, volume: 0.6, speed: 0.9 + 0.04 * shown[t] % 0.5);
        }
      }
    }
    if (moved) setState(() {});
  }

  bool get _hopping {
    final targets = _targets(_shown);
    for (final e in targets.entries) {
      final shown = _rels[e.key];
      if (shown == null) continue;
      for (var t = 0; t < shown.length; t++) {
        if (shown[t] < e.value[t]) return true;
      }
    }
    return false;
  }

  @override
  void dispose() {
    _apply?.cancel();
    _shake?.cancel();
    _ticker.dispose();
    _pulse.dispose();
    super.dispose();
  }

  // ---- interaction -------------------------------------------------------

  bool get _myTurn => _shown['turn'] == _me;
  bool get _idle => !_tumbling && _apply == null && !_hopping;
  bool get _canRoll => _myTurn && _shown['phase'] == 'roll' && _idle;
  bool get _canPick => _myTurn && _shown['phase'] == 'move' && _idle;

  int get _mySeat => (_shown['seats'] as Map)[_me] as int? ?? 0;

  void _roll() {
    if (!_canRoll) return;
    HapticFeedback.selectionClick();
    _session.sendAction({'type': 'roll'});
  }

  void _tapBoard(Offset p, double side) {
    if (!_canPick) return;
    final cell = side / 15;
    int? best;
    var bestD = cell * 1.6;
    for (final t in (_shown['movable'] as List).cast<int>()) {
      final pos = ludoTokenPosition(_mySeat, t, _rels[_mySeat]![t], cell);
      final d = (pos - p).distance;
      if (d < bestD) {
        bestD = d;
        best = t;
      }
    }
    if (best == null) return;
    HapticFeedback.selectionClick();
    _session.sendAction({'type': 'move', 'token': best});
  }

  // ---- text --------------------------------------------------------------

  String _name(String id) => playerLabel(_session, id);

  String _headline() {
    final last = _shown['last'] as Map?;
    final turn = _shown['turn'] as String?;
    if (last == null) {
      return turn == _me ? 'Roll the die to start' : '';
    }
    final who = last['player'] as String;
    final verb = who == _me ? 'rolled' : 'rolled';
    final die = last['die'];
    switch (last['kind']) {
      case 'pass':
        return last['reason'] == 'sixes'
            ? '${_name(who)} rolled three 6s in a row. Turn lost!'
            : '${_name(who)} $verb $die. No move.';
      case 'roll':
        return '${_name(who)} $verb $die';
      default:
        final captured = (last['captured'] as List).length;
        if (captured > 0) {
          return '${_name(who)} $verb $die and sent '
              '${captured == 1 ? 'a token' : '$captured tokens'} home!';
        }
        if (last['to'] == LudoBoard.home) {
          return '${_name(who)} $verb $die and got a token home!';
        }
        return '${_name(who)} $verb $die';
    }
  }

  String _prompt() {
    final turn = _shown['turn'] as String?;
    if (turn == null) return '';
    if (turn == _me) {
      return _shown['phase'] == 'move'
          ? 'Tap a glowing token'
          : 'Your turn: tap the die';
    }
    return "${_session.player(turn)?.name ?? 'Player'}'s turn";
  }

  // ---- build -------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final order = (_shown['order'] as List).cast<String>();
    final seatOf = (_shown['seats'] as Map).cast<String, int>();
    final tokens = (_shown['tokens'] as Map).cast<String, List>();
    final turn = _shown['turn'] as String?;
    final seats = [for (final id in order) seatOf[id]!];

    final chips = Wrap(
      spacing: 8,
      runSpacing: 6,
      alignment: WrapAlignment.center,
      children: [
        for (final id in order)
          PlayerChip(
            name: _name(id),
            color: ludoColor(seatOf[id]!),
            active: turn == id,
            score: tokens[id]!.where((r) => r == LudoBoard.home).length,
          ),
      ],
    );

    Widget die(double size) => GestureDetector(
      key: const ValueKey('ludo-die'),
      onTap: _roll,
      child: DieFace(
        face: _face,
        size: size,
        glow: _canRoll
            ? 0.4 + 0.4 * math.sin(_pulse.value * 2 * math.pi).abs()
            : 0,
        color: turn == null ? Colors.white54 : Colors.white,
      ),
    );

    Widget info(double dieSize) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedBuilder(
          animation: _pulse,
          builder: (context, _) => die(dieSize),
        ),
        const SizedBox(height: 8),
        Text(
          _headline(),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 2),
        Text(
          _prompt(),
          key: const ValueKey('ludo-prompt'),
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: FunzyColors.textMuted,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );

    Widget board(double side) {
      final movable = <(int, int)>{
        if (_canPick)
          for (final t in (_shown['movable'] as List).cast<int>()) (_mySeat, t),
      };
      return SizedBox.square(
        key: const ValueKey('ludo-board'),
        dimension: side,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => _tapBoard(d.localPosition, side),
          child: AnimatedBuilder(
            animation: _pulse,
            builder: (context, _) => CustomPaint(
              painter: LudoPainter(
                seats: seats,
                tokens: _rels,
                movable: movable,
                pulse: _pulse.value,
                turnSeat: turn == null ? null : seatOf[turn],
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth > box.maxHeight * 1.25;
          if (wide) {
            final side = math.min(box.maxHeight - 8, box.maxWidth - 220);
            return Row(
              children: [
                Center(child: board(math.max(120, side))),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [chips, const SizedBox(height: 12), info(56)],
                  ),
                ),
              ],
            );
          }
          // Portrait: names on top, board, then the die and what happened.
          const bottom = 150.0;
          final side = math.max(
            120.0,
            math.min(box.maxWidth, box.maxHeight - bottom - 60),
          );
          return Column(
            children: [
              const SizedBox(height: 8),
              chips,
              const SizedBox(height: 8),
              Expanded(child: Center(child: board(side))),
              const SizedBox(height: 8),
              SizedBox(
                height: bottom - 8,
                child: FittedBox(fit: BoxFit.scaleDown, child: info(56)),
              ),
            ],
          );
        },
      ),
    );
  }
}
