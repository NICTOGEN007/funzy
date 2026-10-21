import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';

import '../../audio/sfx.dart';
import '../../ui/theme.dart';
import '../shared/player_chip.dart';
import '../shared/state_builder.dart';
import 'painter.dart';

// The theme's buttons are full width and 58 tall; these sit in small panels.
final _compact = OutlinedButton.styleFrom(
  minimumSize: const Size(0, 40),
  padding: const EdgeInsets.symmetric(horizontal: 14),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
);
final _compactFilled = FilledButton.styleFrom(
  minimumSize: const Size(0, 40),
  padding: const EdgeInsets.symmetric(horizontal: 18),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
);

class BattleshipView extends StatelessWidget {
  const BattleshipView({super.key, required this.session});

  final GameSession session;

  void _sounds(Map<String, dynamic>? prev, Map<String, dynamic> s) {
    final sfx = SfxService.instance;
    final last = s['last'] as Map?;
    if (last != null && last['cell'] != null && s['shots'] != prev?['shots']) {
      switch (last['result']) {
        case 'sunk':
          sfx.play(Sfx.crash);
        case 'hit':
          sfx.play(Sfx.hitHeavy);
        default:
          sfx.play(Sfx.puckWall, volume: 0.8);
      }
    }
    if (prev?['phase'] == 'placing' && s['phase'] == 'battle') {
      sfx.play(Sfx.start);
    }
    if (s['phase'] == 'over' && prev?['phase'] != 'over') {
      final won = session.result?.winners.contains(session.localPlayerId);
      Future<void>.delayed(
        const Duration(milliseconds: 400),
        () => sfx.play(won == true ? Sfx.win : Sfx.blocked),
      );
    } else if (s['turn'] == session.localPlayerId &&
        prev?['turn'] != session.localPlayerId) {
      Future<void>.delayed(
        const Duration(milliseconds: 350),
        () => sfx.play(Sfx.turn),
      );
    }
  }

  @override
  Widget build(BuildContext context) => GameStateBuilder(
    session: session,
    onChange: _sounds,
    builder: (context, state, _) =>
        _BattleshipBody(session: session, state: state),
  );
}

class _Placed {
  const _Placed(this.r, this.c, this.horizontal);
  final int r;
  final int c;
  final bool horizontal;
}

class _BattleshipBody extends StatefulWidget {
  const _BattleshipBody({required this.session, required this.state});

  final GameSession session;
  final Map<String, dynamic> state;

  @override
  State<_BattleshipBody> createState() => _BattleshipBodyState();
}

class _BattleshipBodyState extends State<_BattleshipBody>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  )..repeat(reverse: true);

  // Fleet editor: which ship goes where. Index = position in the fleet list.
  final Map<int, _Placed> _placed = {};
  int? _selectedShip = 0;
  bool _horizontal = true;
  int? _hover; // cell under a finger while placing
  int? _target; // cell lined up to fire at
  final _rng = math.Random();

  GameSession get _session => widget.session;
  Map<String, dynamic> get _s => widget.state;
  String get _me => _session.localPlayerId;
  bool get _myTurn => _s['turn'] == _me;
  String get _phase => _s['phase'] as String;
  bool get _iPlaced => (_s['placed'] as Map)[_me] == true;

  @override
  void didUpdateWidget(_BattleshipBody old) {
    super.didUpdateWidget(old);
    if (_s['shots'] != old.state['shots']) _target = null;
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  // ---- fleet editor ------------------------------------------------------

  List<int>? _cellsOf(int ship, _Placed p) => BattleshipBoard.shipCells(
    p.r,
    p.c,
    BattleshipBoard.fleet[ship],
    p.horizontal,
  );

  Set<int> _taken({int? except}) => {
    for (final e in _placed.entries)
      if (e.key != except) ...?_cellsOf(e.key, e.value),
  };

  List<int>? _previewCells() {
    final ship = _selectedShip, cell = _hover;
    if (ship == null || cell == null) return null;
    return BattleshipBoard.shipCells(
      cell ~/ 10,
      cell % 10,
      BattleshipBoard.fleet[ship],
      _horizontal,
    );
  }

  int? _nextUnplaced() {
    for (var i = 0; i < BattleshipBoard.fleet.length; i++) {
      if (!_placed.containsKey(i)) return i;
    }
    return null;
  }

  void _tapPlacing(int cell) {
    // Tapping a ship that is already down picks it up again.
    for (final e in _placed.entries) {
      if ((_cellsOf(e.key, e.value) ?? const []).contains(cell)) {
        setState(() {
          _selectedShip = e.key;
          _horizontal = e.value.horizontal;
          _placed.remove(e.key);
        });
        return;
      }
    }
    final ship = _selectedShip;
    if (ship == null) return;
    final cells = BattleshipBoard.shipCells(
      cell ~/ 10,
      cell % 10,
      BattleshipBoard.fleet[ship],
      _horizontal,
    );
    if (cells == null || cells.any(_taken().contains)) {
      HapticFeedback.heavyImpact();
      return;
    }
    HapticFeedback.selectionClick();
    setState(() {
      _placed[ship] = _Placed(cell ~/ 10, cell % 10, _horizontal);
      _selectedShip = _nextUnplaced();
      _hover = null;
    });
  }

  void _random() {
    final fleet = BattleshipBoard.randomFleet(_rng);
    // randomFleet is in fleet order, so index i is ship i.
    setState(() {
      _placed
        ..clear()
        ..addEntries([
          for (final (i, s) in fleet.indexed)
            MapEntry(i, _Placed(s['r'] as int, s['c'] as int, s['h'] as bool)),
        ]);
      _selectedShip = null;
    });
  }

  void _ready() {
    if (_placed.length != BattleshipBoard.fleet.length) return;
    _session.sendAction({
      'type': 'place',
      'ships': [
        for (final e in _placed.entries)
          {
            'r': e.value.r,
            'c': e.value.c,
            'len': BattleshipBoard.fleet[e.key],
            'h': e.value.horizontal,
          },
      ],
    });
  }

  void _fire() {
    final cell = _target;
    if (cell == null || !_myTurn) return;
    HapticFeedback.mediumImpact();
    _session.sendAction({'type': 'fire', 'cell': cell});
  }

  // ---- pieces of UI ------------------------------------------------------

  Widget _board({
    required Key key,
    required BattleshipPainter Function(double pulse) painter,
    required double side,
    void Function(int cell)? onTap,
    void Function(int? cell)? onHover,
  }) {
    return SizedBox.square(
      key: key,
      dimension: side,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) => onHover?.call(bsCellAt(e.localPosition, side)),
        onPointerMove: (e) => onHover?.call(bsCellAt(e.localPosition, side)),
        onPointerCancel: (_) => onHover?.call(null),
        onPointerUp: (e) {
          onHover?.call(null);
          final cell = bsCellAt(e.localPosition, side);
          if (cell != null) onTap?.call(cell);
        },
        child: AnimatedBuilder(
          animation: _pulse,
          builder: (context, _) => CustomPaint(painter: painter(_pulse.value)),
        ),
      ),
    );
  }

  Widget _headerChips() {
    final players = (_s['players'] as List).cast<String>();
    final turn = _s['turn'] as String?;
    return Row(
      children: [
        for (final (i, id) in players.indexed) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(
            child: PlayerChip(
              name: playerLabel(_session, id),
              color: i == 0 ? FunzyColors.markX : FunzyColors.markO,
              active: turn == id,
            ),
          ),
        ],
      ],
    );
  }

  Widget _placing(BoxConstraints box) {
    final cellsPreview = _previewCells();
    final valid = cellsPreview != null && !cellsPreview.any(_taken().contains);
    final fleetCells = [
      for (final e in _placed.entries) _cellsOf(e.key, e.value)!,
    ];
    final wide = box.maxWidth > box.maxHeight * 1.2;
    final side = math.max(
      120.0,
      wide
          ? math.min(box.maxHeight - 8, box.maxWidth - 240)
          : math.min(box.maxWidth, box.maxHeight - 230),
    );
    final board = _board(
      key: const ValueKey('bs-mine'),
      side: side,
      painter: (pulse) => BattleshipPainter(
        ships: fleetCells,
        preview: _iPlaced ? const [] : (cellsPreview ?? const []),
        previewValid: valid,
        pulse: pulse,
      ),
      onTap: _iPlaced ? null : _tapPlacing,
      onHover: _iPlaced ? null : (c) => setState(() => _hover = c),
    );
    final done = _placed.length == BattleshipBoard.fleet.length;
    final panel = _iPlaced
        ? Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              'Fleet ready. Waiting for the other captain...',
              key: const ValueKey('bs-waiting'),
              textAlign: TextAlign.center,
              style: funzyDisplay(size: 18, color: FunzyColors.textMuted),
            ),
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                alignment: WrapAlignment.center,
                children: [
                  for (var i = 0; i < BattleshipBoard.fleet.length; i++)
                    ChoiceChip(
                      key: ValueKey('ship-$i'),
                      label: Text(
                        '${BattleshipBoard.names[i]} ${BattleshipBoard.fleet[i]}',
                      ),
                      avatar: _placed.containsKey(i)
                          ? const Icon(Icons.check_rounded, size: 16)
                          : null,
                      selected: _selectedShip == i,
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      showCheckmark: false,
                      selectedColor: FunzyColors.primary,
                      labelStyle: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                        color: _selectedShip == i
                            ? FunzyColors.onAccent
                            : Colors.white,
                      ),
                      onSelected: _placed.containsKey(i)
                          ? null
                          : (_) => setState(() => _selectedShip = i),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                alignment: WrapAlignment.center,
                children: [
                  OutlinedButton.icon(
                    style: _compact,
                    key: const ValueKey('bs-rotate'),
                    onPressed: () => setState(() => _horizontal = !_horizontal),
                    icon: Icon(
                      _horizontal
                          ? Icons.swap_horiz_rounded
                          : Icons.swap_vert_rounded,
                    ),
                    label: Text(_horizontal ? 'Across' : 'Down'),
                  ),
                  OutlinedButton(
                    style: _compact,
                    key: const ValueKey('bs-random'),
                    onPressed: _random,
                    child: const Text('Random'),
                  ),
                  OutlinedButton(
                    style: _compact,
                    key: const ValueKey('bs-clear'),
                    onPressed: _placed.isEmpty
                        ? null
                        : () => setState(() {
                            _placed.clear();
                            _selectedShip = 0;
                          }),
                    child: const Text('Clear'),
                  ),
                  FilledButton(
                    style: _compactFilled,
                    key: const ValueKey('bs-ready'),
                    onPressed: done ? _ready : null,
                    child: const Text('Ready!'),
                  ),
                ],
              ),
            ],
          );
    if (wide) {
      return Row(
        children: [
          Center(child: board),
          const SizedBox(width: 12),
          Expanded(
            child: Center(child: SingleChildScrollView(child: panel)),
          ),
        ],
      );
    }
    return _scrolling(box, [board, const SizedBox(height: 6), panel]);
  }

  /// A centred column that scrolls instead of overflowing on small screens.
  Widget _scrolling(BoxConstraints box, List<Widget> children) =>
      SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [...children, const SizedBox(height: 8)],
          ),
        ),
      );

  String _lastText() {
    final last = _s['last'] as Map?;
    if (last == null || last['cell'] == null) return '';
    final mine = last['by'] == _me;
    final who = mine
        ? 'You'
        : (_session.player(last['by'] as String)?.name ?? 'Enemy');
    return switch (last['result']) {
      'sunk' => mine ? 'You sank a ship!' : '$who sank one of your ships!',
      'hit' => mine ? 'Direct hit!' : '$who hit your fleet!',
      _ => mine ? 'You missed.' : '$who missed.',
    };
  }

  Widget _battle(BoxConstraints box) {
    final theirs = _s['theirs'] as Map;
    final mine = _s['mine'] as Map;
    final over = _phase == 'over';
    final last = _s['last'] as Map?;
    final lastByMe = last != null && last['by'] == _me;
    final wide = box.maxWidth > box.maxHeight * 1.3;
    final big = math.max(
      120.0,
      wide
          ? math.min(box.maxHeight - 8, (box.maxWidth - 24) * 0.58)
          : math.min(box.maxWidth, box.maxHeight * 0.52),
    );
    final small = math.max(
      90.0,
      wide
          ? math.min(box.maxHeight - 120, box.maxWidth - big - 24)
          : math.min(box.maxWidth * 0.62, box.maxHeight * 0.3),
    );
    final shotsOnMe = (mine['shots'] as List).cast<int>();
    final myShips = (mine['ships'] as List)
        .map((s) => (s as List).cast<int>())
        .toList();
    final myCells = {for (final s in myShips) ...s};

    final enemy = _board(
      key: const ValueKey('bs-enemy'),
      side: big,
      painter: (pulse) => BattleshipPainter(
        ships: over
            ? ((theirs['ships'] as List?) ?? const [])
                  .map((s) => (s as List).cast<int>())
                  .toList()
            : const [],
        sunk: (theirs['sunk'] as List)
            .map((s) => (s as List).cast<int>())
            .toList(),
        hits: (theirs['hits'] as List).cast<int>().toSet(),
        misses: (theirs['misses'] as List).cast<int>().toSet(),
        selected: _myTurn ? _target : null,
        lastShot: lastByMe ? last['cell'] as int : null,
        pulse: pulse,
      ),
      onTap: _myTurn ? (c) => setState(() => _target = c) : null,
    );
    final mineBoard = _board(
      key: const ValueKey('bs-mine'),
      side: small,
      painter: (pulse) => BattleshipPainter(
        ships: myShips,
        hits: {
          for (final c in shotsOnMe)
            if (myCells.contains(c)) c,
        },
        misses: {
          for (final c in shotsOnMe)
            if (!myCells.contains(c)) c,
        },
        lastShot: last != null && !lastByMe ? last['cell'] as int : null,
        pulse: pulse,
      ),
    );
    final alreadyShot = {
      ...(theirs['hits'] as List).cast<int>(),
      ...(theirs['misses'] as List).cast<int>(),
    };
    final canFire =
        _myTurn && _target != null && !alreadyShot.contains(_target);
    final status = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _lastText(),
          key: const ValueKey('bs-last'),
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        if (!over)
          _myTurn
              ? FilledButton.icon(
                  style: _compactFilled,
                  key: const ValueKey('bs-fire'),
                  onPressed: canFire ? _fire : null,
                  icon: const Icon(Icons.gps_fixed_rounded),
                  label: Text(_target == null ? 'Pick a target' : 'FIRE!'),
                )
              : Text(
                  'Enemy is aiming...',
                  key: const ValueKey('bs-aiming'),
                  style: const TextStyle(
                    color: FunzyColors.textMuted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
      ],
    );
    if (wide) {
      return Row(
        children: [
          Center(child: enemy),
          const SizedBox(width: 12),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                child: Column(
                  children: [mineBoard, const SizedBox(height: 8), status],
                ),
              ),
            ),
          ),
        ],
      );
    }
    return _scrolling(box, [
      enemy,
      const SizedBox(height: 6),
      status,
      const SizedBox(height: 6),
      mineBoard,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        children: [
          const SizedBox(height: 8),
          _headerChips(),
          const SizedBox(height: 8),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) =>
                  _phase == 'placing' ? _placing(box) : _battle(box),
            ),
          ),
        ],
      ),
    );
  }
}
