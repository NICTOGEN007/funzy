import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';

import '../../audio/sfx.dart';
import '../../ui/theme.dart';
import 'painter.dart';
import '../../ui/haptics.dart';

/// Taps sent per second at most. The host only counts
/// [TugOfWar.maxTapsPerSecond]; a few spare absorb timing jitter.
const _sendLimit = TugOfWar.maxTapsPerSecond + 3;

String teamName(int team) => team == 0 ? 'PINK' : 'CYAN';

class TugOfWarView extends StatefulWidget {
  const TugOfWarView({super.key, required this.session});

  final GameSession session;

  @override
  State<TugOfWarView> createState() => _TugOfWarViewState();
}

class _Ripple {
  _Ripple(this.at, this.born);
  final Offset at;
  final double born;
}

class _TugOfWarViewState extends State<TugOfWarView>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_frame);
  StreamSubscription<Map<String, dynamic>>? _sub;
  Map<String, dynamic> _state = const {};

  double _now = 0; // seconds on the ticker's clock
  double _shownPos = 0; // rope, eased towards the host's value
  double _myEffort = 0, _theirEffort = 0;
  final _sent = <double>[];
  final _ripples = <_Ripple>[];
  final _focus = FocusNode();
  double _goUntil = -1;
  int _lastCount = -1;
  String _lastPhase = '';
  int _lastRound = 0;
  Duration _lastFrame = Duration.zero;
  int _theirTapTotal = 0; // opposing team's taps seen so far this round

  GameSession get _session => widget.session;
  SfxService get _sfx => SfxService.instance;
  String get _me => _session.localPlayerId;

  Map<String, int> get _teams =>
      ((_state['teams'] as Map?) ?? const {}).cast<String, int>();
  int get _myTeam => _teams[_me] ?? 0;
  bool get _mirror => _myTeam == 1;
  String get _phase => (_state['phase'] as String?) ?? 'countdown';

  @override
  void initState() {
    super.initState();
    _ticker.start();
    final first = _session.latestState;
    if (first != null) _onState(first);
    _sub = _session.states.listen((s) {
      _onState(s);
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _ticker.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onState(Map<String, dynamic> s) {
    final phase = s['phase'] as String;
    if (phase == 'countdown') {
      final n = (s['left'] as num).ceil();
      if (n != _lastCount) {
        _lastCount = n;
        _sfx.play(Sfx.beep);
      }
    }
    if (phase == 'play' && _lastPhase == 'countdown') {
      _sfx.play(Sfx.go);
      _goUntil = _now + 0.7;
      _lastCount = -1;
    }
    if (phase == 'end' && _lastPhase == 'play') {
      final team = s['roundWinner'] as int;
      final mine = ((s['teams'] as Map).cast<String, int>())[_me] ?? 0;
      _sfx.play(team == mine ? Sfx.win : Sfx.blocked);
      Haptics.medium();
    }
    if ((s['round'] as int) != _lastRound) {
      _lastRound = s['round'] as int;
      _shownPos = 0;
      _theirTapTotal = 0;
    }
    // The other team strains harder the more taps they land.
    final teams = ((s['teams'] as Map).cast<String, int>());
    final mine = teams[_me] ?? 0;
    final taps = ((s['taps'] as Map).cast<String, int>());
    final theirs = taps.entries
        .where((e) => (teams[e.key] ?? mine) != mine)
        .fold<int>(0, (a, e) => a + e.value);
    if (theirs > _theirTapTotal) {
      _theirEffort = math.min(
        1,
        _theirEffort + 0.12 * (theirs - _theirTapTotal),
      );
    }
    _theirTapTotal = theirs;
    _lastPhase = phase;
    _state = s;
  }

  void _frame(Duration elapsed) {
    final dt = math.min(0.05, (elapsed - _lastFrame).inMicroseconds / 1e6);
    _lastFrame = elapsed;
    _now += dt;
    if (_state.isEmpty) return;
    final target =
        ((_state['pos'] as num?) ?? 0).toDouble() * (_mirror ? -1 : 1);
    _shownPos += (target - _shownPos) * math.min(1, dt * 14);
    _myEffort = math.max(0, _myEffort - dt * 2.2);
    _theirEffort = math.max(0, _theirEffort - dt * 2.2);
    _ripples.removeWhere((r) => _now - r.born > 0.5);
    setState(() {});
  }

  // ---- tapping -----------------------------------------------------------

  void _tap([Offset? at]) {
    if (_phase != 'play') return;
    _sent.removeWhere((t) => t < _now - 1);
    if (_sent.length >= _sendLimit) return;
    _sent.add(_now);
    _session.sendAction({'type': 'tap'});
    _myEffort = math.min(1, _myEffort + 0.25);
    if (at != null) _ripples.add(_Ripple(at, _now));
    Haptics.selection();
    _sfx.play(Sfx.tap, volume: 0.35);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is KeyDownEvent) {
      _tap();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // ---- pieces ------------------------------------------------------------

  Widget _names(bool mine) {
    final teams = _teams;
    final taps = ((_state['taps'] as Map?) ?? const {}).cast<String, int>();
    final team = mine ? _myTeam : 1 - _myTeam;
    final ids = [
      for (final e in teams.entries)
        if (e.value == team) e.key,
    ];
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      alignment: mine ? WrapAlignment.start : WrapAlignment.end,
      children: [
        for (final id in ids)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: tugTeamColors[team].withValues(
                alpha: id == _me ? 0.35 : 0.18,
              ),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '${id == _me ? 'You' : (_session.player(id)?.name ?? '?')} ${taps[id] ?? 0}',
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
            ),
          ),
      ],
    );
  }

  Widget _pips(int team) {
    final wins = (_state['wins'] as List).cast<int>()[team];
    final target = _state['target'] as int;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < target; i++)
          Container(
            width: 14,
            height: 14,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: i < wins ? tugTeamColors[team] : Colors.transparent,
              border: Border.all(color: tugTeamColors[team], width: 2),
            ),
          ),
      ],
    );
  }

  Widget? _banner() {
    final phase = _phase;
    String? text;
    Color color = FunzyColors.ink;
    if (phase == 'countdown') {
      text = '${(_state['left'] as num).ceil()}';
      color = FunzyColors.gold;
    } else if (phase == 'play' && _now < _goUntil) {
      text = 'PULL!';
      color = FunzyColors.primary;
    } else if (phase == 'end' || phase == 'over') {
      final team = _state['roundWinner'] as int;
      if (team >= 0) {
        text = team == _myTeam
            ? 'YOUR TEAM WINS!'
            : '${teamName(team)} TEAM WINS!';
        color = tugTeamColors[team];
      }
    }
    if (text == null) return null;
    return Center(
      child: Container(
        key: const ValueKey('tug-banner'),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
        decoration: BoxDecoration(
          color: FunzyColors.surface.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(text, style: funzyDisplay(size: 34, color: color)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_state.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    final teams = _teams;
    final mineCount = teams.values.where((t) => t == _myTeam).length;
    final theirCount = teams.length - mineCount;
    final clock = (_state['clock'] as num).ceil();
    final myColor = tugTeamColors[_myTeam];
    final theirColor = tugTeamColors[1 - _myTeam];
    final padActive = _phase == 'play';

    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(
          children: [
            const SizedBox(height: 6),
            Row(
              children: [
                _pips(_myTeam),
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        'ROUND ${_state['round']}',
                        style: funzyDisplay(
                          size: 14,
                          color: FunzyColors.textMuted,
                        ),
                      ),
                      Text(
                        '$clock',
                        key: const ValueKey('tug-clock'),
                        style: funzyDisplay(
                          size: 26,
                          color: clock <= 5
                              ? FunzyColors.deep(FunzyColors.markX)
                              : FunzyColors.ink,
                        ),
                      ),
                    ],
                  ),
                ),
                _pips(1 - _myTeam),
              ],
            ),
            Expanded(
              flex: 5,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: TugPainter(
                        pos: _shownPos,
                        leftColor: myColor,
                        rightColor: theirColor,
                        leftCount: mineCount,
                        rightCount: theirCount,
                        leftEffort: _myEffort,
                        rightEffort: math.min(
                          1,
                          _theirEffort + (_phase == 'play' ? 0.35 : 0),
                        ),
                        time: _now,
                      ),
                    ),
                  ),
                  if (_banner() case final b?) Positioned.fill(child: b),
                ],
              ),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _names(true)),
                const SizedBox(width: 8),
                Expanded(child: _names(false)),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              flex: 4,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: LayoutBuilder(
                  builder: (context, box) => Listener(
                    key: const ValueKey('tug-pad'),
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (e) => _tap(e.localPosition),
                    child: AnimatedScale(
                      scale: _myEffort > 0.2 ? 0.985 : 1,
                      duration: const Duration(milliseconds: 60),
                      child: Container(
                        decoration: BoxDecoration(
                          color: padActive
                              ? myColor
                              : myColor.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(36),
                          boxShadow: [
                            if (padActive)
                              BoxShadow(
                                color: myColor.withValues(alpha: 0.4),
                                blurRadius: 24,
                              ),
                          ],
                        ),
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: CustomPaint(
                                painter: _RipplePainter(_ripples, _now),
                              ),
                            ),
                            Center(
                              child: Text(
                                padActive ? 'TAP! TAP! TAP!' : 'GET READY',
                                style: funzyDisplay(
                                  size: math.min(38, box.maxHeight * 0.3),
                                  color: FunzyColors.onAccent,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RipplePainter extends CustomPainter {
  _RipplePainter(this.ripples, this.now);

  final List<_Ripple> ripples;
  final double now;

  @override
  void paint(Canvas canvas, Size size) {
    for (final r in ripples) {
      final k = ((now - r.born) / 0.5).clamp(0.0, 1.0);
      canvas.drawCircle(
        r.at,
        20 + 90 * k,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5 * (1 - k)
          ..color = Colors.white.withValues(alpha: 0.7 * (1 - k)),
      );
    }
  }

  @override
  bool shouldRepaint(_RipplePainter old) => true;
}
