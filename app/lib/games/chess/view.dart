import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:funzy_core/funzy_core.dart';

import '../../audio/sfx.dart';
import '../../ui/theme.dart';
import '../shared/player_chip.dart';
import '../shared/state_builder.dart';
import 'painter.dart';
import 'pieces.dart';

class ChessView extends StatelessWidget {
  const ChessView({super.key, required this.session});

  final GameSession session;

  void _sounds(Map<String, dynamic>? prev, Map<String, dynamic> s) {
    final sfx = SfxService.instance;
    final last = s['last'] as Map?;
    if (last != null && s['plies'] != prev?['plies']) {
      sfx.play(last['capture'] == true ? Sfx.hitLight : Sfx.select);
      if (s['check'] == true) {
        Future<void>.delayed(
          const Duration(milliseconds: 250),
          () => sfx.play(Sfx.blocked),
        );
      }
    }
    if (s['turn'] == null && prev?['turn'] != null) {
      final won = session.result?.winners.contains(session.localPlayerId);
      Future<void>.delayed(
        const Duration(milliseconds: 350),
        () => sfx.play(won == true ? Sfx.win : Sfx.crash),
      );
    } else if (s['turn'] == session.localPlayerId &&
        prev?['turn'] != session.localPlayerId &&
        s['check'] != true) {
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
        _ChessBody(session: session, state: state, previous: previous),
  );
}

class _ChessBody extends StatefulWidget {
  const _ChessBody({
    required this.session,
    required this.state,
    required this.previous,
  });

  final GameSession session;
  final Map<String, dynamic> state;
  final Map<String, dynamic>? previous;

  @override
  State<_ChessBody> createState() => _ChessBodyState();
}

class _ChessBodyState extends State<_ChessBody>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
    value: 1,
  );
  int? _selected;
  (int, int)? _promoting; // a pawn move waiting for a piece choice

  GameSession get _session => widget.session;
  Map<String, dynamic> get _s => widget.state;
  String get _me => _session.localPlayerId;
  bool get _myTurn => _s['turn'] == _me;
  bool get _flipped => _s['black'] == _me;
  List<String> get _board => (_s['board'] as List).cast<String>();
  List<List<int>> get _moves =>
      (_s['moves'] as List).map((m) => (m as List).cast<int>()).toList();

  @override
  void didUpdateWidget(_ChessBody old) {
    super.didUpdateWidget(old);
    if (_s['plies'] != old.state['plies']) {
      _selected = null;
      _promoting = null;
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

  bool _isPromotion(int from, int to) {
    final p = _board[from];
    return p.toUpperCase() == 'P' && (to ~/ 8 == 0 || to ~/ 8 == 7);
  }

  void _tap(Offset p, double side) {
    if (!_myTurn || _promoting != null) return;
    final sq = chessSquareAt(p, side, _flipped);
    if (sq == null) return;
    final from = _selected;
    if (from != null && _moves.any((m) => m[0] == from && m[1] == sq)) {
      HapticFeedback.selectionClick();
      if (_isPromotion(from, sq)) {
        setState(() => _promoting = (from, sq));
      } else {
        setState(() => _selected = null);
        _session.sendAction({'from': from, 'to': sq});
      }
      return;
    }
    final movable = {for (final m in _moves) m[0]};
    setState(() => _selected = movable.contains(sq) && sq != from ? sq : null);
  }

  void _promote(String piece) {
    final move = _promoting;
    if (move == null) return;
    setState(() {
      _promoting = null;
      _selected = null;
    });
    _session.sendAction({'from': move.$1, 'to': move.$2, 'promo': piece});
  }

  Future<void> _confirmResign() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Resign?'),
        content: const Text('Your opponent wins the game.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep playing'),
          ),
          TextButton(
            key: const ValueKey('chess-resign-yes'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Resign'),
          ),
        ],
      ),
    );
    if (yes == true) _session.sendAction({'type': 'resign'});
  }

  Widget _tray(String id, bool white) {
    final taken =
        ((_s[white ? 'takenByWhite' : 'takenByBlack']) as List)
            .cast<String>()
            .toList()
          ..sort((a, b) => chessPieceValue(b).compareTo(chessPieceValue(a)));
    return SizedBox(
      height: 18,
      child: Row(
        children: [
          for (final p in taken)
            Padding(
              padding: const EdgeInsets.only(right: 1),
              child: ChessPieceIcon(p, size: 18),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final white = _s['white'] as String, black = _s['black'] as String;
    final turn = _s['turn'] as String?;
    final board = _board;
    final check = _s['check'] == true;
    final moves = _myTurn ? _moves : const <List<int>>[];
    final selected = _selected;
    final targets = {
      for (final m in moves)
        if (m[0] == selected) m[1],
    };
    int? checkSquare;
    if (check && turn != null) {
      final king = turn == white ? 'K' : 'k';
      checkSquare = board.indexOf(king);
    }

    Widget side(String id, bool isWhite) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PlayerChip(
            name: playerLabel(_session, id),
            color: isWhite ? chessWhiteFill : const Color(0xFF9C7BFF),
            active: turn == id,
          ),
          const SizedBox(height: 2),
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: _tray(id, isWhite),
          ),
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        children: [
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              side(white, true),
              const SizedBox(width: 10),
              side(black, false),
            ],
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final boardSide = math.max(
                  120.0,
                  math.min(box.maxWidth, box.maxHeight),
                );
                return Center(
                  child: SizedBox.square(
                    key: const ValueKey('chess-board'),
                    dimension: boardSide,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTapUp: (d) => _tap(d.localPosition, boardSide),
                            child: AnimatedBuilder(
                              animation: _anim,
                              builder: (context, _) => CustomPaint(
                                painter: ChessPainter(
                                  board: board,
                                  previous: (widget.previous?['board'] as List?)
                                      ?.cast<String>(),
                                  flipped: _flipped,
                                  selected: selected,
                                  targets: targets,
                                  last: _s['last'] as Map?,
                                  checkSquare: checkSquare,
                                  t: _anim.value,
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (_promoting != null)
                          Positioned.fill(
                            child: _PromotionPicker(
                              white: _me == white,
                              onPick: _promote,
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    turn == null
                        ? ''
                        : turn == _me
                        ? (check ? 'Check! Your move' : 'Your turn')
                        : 'Waiting for ${_session.player(turn)?.name ?? 'opponent'}...',
                    key: const ValueKey('chess-status'),
                    style: const TextStyle(
                      color: FunzyColors.textMuted,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (turn != null)
                  TextButton.icon(
                    key: const ValueKey('chess-resign'),
                    onPressed: _confirmResign,
                    icon: const Icon(Icons.flag_rounded, size: 18),
                    label: const Text('Resign'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PromotionPicker extends StatelessWidget {
  const _PromotionPicker({required this.white, required this.onPick});

  final bool white;
  final void Function(String piece) onPick;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.black.withValues(alpha: 0.6),
      alignment: Alignment.center,
      child: FittedBox(
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: FunzyColors.surface,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Promote to...', style: funzyDisplay(size: 20)),
              const SizedBox(height: 10),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final p in const ['q', 'r', 'b', 'n'])
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: InkWell(
                        key: ValueKey('promo-$p'),
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => onPick(p),
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: chessLight,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: ChessPieceIcon(
                            white ? p.toUpperCase() : p,
                            size: 56,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
