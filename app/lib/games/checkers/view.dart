import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:funzy_core/funzy_core.dart';

import '../../audio/sfx.dart';
import '../../ui/theme.dart';
import '../shared/player_chip.dart';
import '../shared/state_builder.dart';
import 'painter.dart';

class CheckersView extends StatelessWidget {
  const CheckersView({super.key, required this.session});

  final GameSession session;

  void _sounds(Map<String, dynamic>? prev, Map<String, dynamic> s) {
    final sfx = SfxService.instance;
    final last = s['last'] as Map?;
    if (last != null && last != prev?['last']) {
      if (last['crowned'] == true) {
        sfx.play(Sfx.ladder);
      } else if (last['captured'] != null) {
        sfx.play(Sfx.hitLight);
      } else {
        sfx.play(Sfx.select);
      }
    }
    if (s['turn'] == null && prev?['turn'] != null) {
      final counts = (s['counts'] as Map).cast<String, int>();
      final mine = counts[session.localPlayerId] ?? 0;
      final theirs = counts.entries
          .where((e) => e.key != session.localPlayerId)
          .fold(0, (a, e) => a + e.value);
      Future<void>.delayed(
        const Duration(milliseconds: 300),
        () => sfx.play(mine > theirs ? Sfx.win : Sfx.blocked),
      );
    } else if (s['turn'] == session.localPlayerId &&
        prev?['turn'] != session.localPlayerId &&
        last?['more'] != true) {
      Future<void>.delayed(
        const Duration(milliseconds: 300),
        () => sfx.play(Sfx.turn),
      );
    }
  }

  @override
  Widget build(BuildContext context) => GameStateBuilder(
    session: session,
    onChange: _sounds,
    builder: (context, state, previous) =>
        _CheckersBody(session: session, state: state, previous: previous),
  );
}

class _CheckersBody extends StatefulWidget {
  const _CheckersBody({
    required this.session,
    required this.state,
    required this.previous,
  });

  final GameSession session;
  final Map<String, dynamic> state;
  final Map<String, dynamic>? previous;

  @override
  State<_CheckersBody> createState() => _CheckersBodyState();
}

class _CheckersBodyState extends State<_CheckersBody>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    value: 1,
  );
  int? _selected;

  GameSession get _session => widget.session;
  Map<String, dynamic> get _s => widget.state;
  String get _me => _session.localPlayerId;
  bool get _myTurn => _s['turn'] == _me;
  bool get _flipped => _s['second'] == _me;

  List<List<int>> get _moves =>
      (_s['moves'] as List).map((m) => (m as List).cast<int>()).toList();

  @override
  void didUpdateWidget(_CheckersBody old) {
    super.didUpdateWidget(old);
    final before = (old.state['board'] as List).cast<int>();
    final now = (_s['board'] as List).cast<int>();
    var changed = false;
    for (var i = 0; i < 64 && !changed; i++) {
      changed = before[i] != now[i];
    }
    if (changed) {
      _selected = null;
      if (MediaQuery.disableAnimationsOf(context)) {
        _anim.value = 1;
      } else {
        _anim.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  void _tap(Offset p, double side) {
    if (!_myTurn) return;
    final sq = checkersSquareAt(p, side, _flipped);
    if (sq == null) return;
    final selected = _selected;
    if (selected != null && _moves.any((m) => m[0] == selected && m[1] == sq)) {
      HapticFeedback.selectionClick();
      setState(() => _selected = null);
      _session.sendAction({'from': selected, 'to': sq});
      return;
    }
    final from = {for (final m in _moves) m[0]};
    setState(() => _selected = from.contains(sq) && sq != selected ? sq : null);
  }

  @override
  Widget build(BuildContext context) {
    final first = _s['first'] as String, second = _s['second'] as String;
    final turn = _s['turn'] as String?;
    final counts = (_s['counts'] as Map).cast<String, int>();
    final board = (_s['board'] as List).cast<int>();
    final chain = _s['chain'] as int?;
    final selected = chain ?? _selected;
    final moves = _myTurn ? _moves : const <List<int>>[];
    final targets = {
      for (final m in moves)
        if (m[0] == selected) m[1],
    };

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        children: [
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: PlayerChip(
                  name: playerLabel(_session, first),
                  color: checkersFirst,
                  active: turn == first,
                  score: counts[first],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PlayerChip(
                  name: playerLabel(_session, second),
                  color: checkersSecond,
                  active: turn == second,
                  score: counts[second],
                ),
              ),
            ],
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final side = math.max(
                  120.0,
                  math.min(box.maxWidth, box.maxHeight),
                );
                return Center(
                  child: SizedBox.square(
                    key: const ValueKey('ck-board'),
                    dimension: side,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (d) => _tap(d.localPosition, side),
                      child: AnimatedBuilder(
                        animation: _anim,
                        builder: (context, _) => CustomPaint(
                          painter: CheckersPainter(
                            board: board,
                            previous: (widget.previous?['board'] as List?)
                                ?.cast<int>(),
                            flipped: _flipped,
                            selected: selected,
                            movable: {for (final m in moves) m[0]},
                            targets: targets,
                            last: _s['last'] as Map?,
                            t: _anim.value,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              turn == null
                  ? ''
                  : turn == _me
                  ? (chain != null
                        ? 'Keep jumping!'
                        : moves.any((m) => (m[0] - m[1]).abs() > 9)
                        ? 'Your turn: you must jump'
                        : 'Your turn')
                  : 'Waiting for ${_session.player(turn)?.name ?? 'opponent'}...',
              key: const ValueKey('ck-status'),
              style: const TextStyle(
                color: FunzyColors.textMuted,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
