import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:funzy_games/funzy_games.dart';

import '../../audio/sfx.dart';
import '../../ui/bounce.dart';
import '../../ui/theme.dart';
import 'painter.dart';

/// Before a match: each player picks one of the fighters and locks in. It
/// ends when both have, or when the clock runs out and the current picks stand.
class FighterSelect extends StatefulWidget {
  const FighterSelect({
    super.key,
    required this.state,
    required this.nameOf,
    required this.onPick,
    required this.onLock,
  });

  /// The host's latest snapshot (see `FighterLogic.stateFor`).
  final Map<String, dynamic> state;
  final String Function(int seat) nameOf;
  final void Function(String id) onPick;
  final VoidCallback onLock;

  @override
  State<FighterSelect> createState() => _FighterSelectState();
}

class _FighterSelectState extends State<FighterSelect>
    with SingleTickerProviderStateMixin {
  // Drives the idle sway of the previews.
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 8),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _clock.stop();
    } else if (!_clock.isAnimating) {
      _clock.repeat();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _fighters =>
      (widget.state['fighters'] as List).cast<Map<String, dynamic>>();
  int get _me => (widget.state['me'] as int?) ?? 0;

  @override
  Widget build(BuildContext context) {
    final fighters = _fighters;
    final me = _me.clamp(0, fighters.length - 1);
    final them = 1 - me;
    final mine = (fighters[me]['st'] as int?) ?? 0;
    final theirs = (fighters[them]['st'] as int?) ?? 0;
    final locked = fighters[me]['lk'] == true;
    final theyLocked = fighters[them]['lk'] == true;
    final left = (widget.state['left'] as num).ceil().clamp(0, 99);

    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF0A0614), Color(0xFF1F0B33), Color(0xFF3A1245)],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'CHOOSE YOUR FIGHTER',
                      style: funzyDisplay(size: 24, letterSpacing: 1),
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '$left',
                    key: const ValueKey('select-countdown'),
                    style: TextStyle(
                      color: left <= 5 ? FunzyColors.markX : Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: Row(
                children: [
                  for (final (i, style) in fighterStyles.indexed)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: _Card(
                          key: ValueKey('fighter-card-${style.id}'),
                          index: i,
                          style: style,
                          clock: _clock,
                          mine: i == mine,
                          lockedIn: locked,
                          theirs: i == theirs
                              ? widget.nameOf(them) + (theyLocked ? ' ✓' : '')
                              : null,
                          // A second pick of the same fighter is fine.
                          onTap: locked
                              ? null
                              : () {
                                  SfxService.instance.play(Sfx.select);
                                  widget.onPick(style.id);
                                },
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    theyLocked
                        ? '${widget.nameOf(them)} is ready'
                        : '${widget.nameOf(them)} is choosing...',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: FunzyColors.onStageMuted),
                  ),
                ),
                const SizedBox(width: 12),
                Bounce(
                  enabled: !locked,
                  sound: Sfx.ready,
                  child: FilledButton.icon(
                    key: const ValueKey('lock-in'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(150, 44),
                    ),
                    onPressed: locked ? null : widget.onLock,
                    icon: Icon(
                      locked ? Icons.check_rounded : Icons.lock_rounded,
                    ),
                    label: Text(locked ? 'LOCKED IN' : 'LOCK IN'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({
    super.key,
    required this.index,
    required this.style,
    required this.clock,
    required this.mine,
    required this.lockedIn,
    required this.theirs,
    required this.onTap,
  });

  final int index;
  final FighterStyle style;
  final Animation<double> clock;
  final bool mine, lockedIn;

  /// The other player's name when they have this one selected.
  final String? theirs;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = Color(style.color);
    // Laid out at a fixed design size and scaled to fit, so it holds together
    // from a tiny window to a tablet.
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: mine ? 0.55 : 0.35),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: mine ? color : Colors.white12,
            width: mine ? 3 : 1.5,
          ),
          boxShadow: [
            if (mine)
              BoxShadow(color: color.withValues(alpha: 0.4), blurRadius: 18),
          ],
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: 150,
            height: 236,
            child: Column(
              children: [
                SizedBox(
                  height: 18,
                  child: theirs == null
                      ? null
                      : FittedBox(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white24,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              theirs!,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                ),
                Expanded(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: _Preview(index, color, clock),
                    ),
                  ),
                ),
                Text(
                  style.name.toUpperCase(),
                  style: funzyDisplay(size: 22, color: color, letterSpacing: 1),
                ),
                const SizedBox(height: 4),
                _Stat('HP', style.hp / 120, color),
                _Stat('SPEED', style.speed / 1.2, color),
                _Stat('POWER', style.damage / 1.12, color),
                const SizedBox(height: 4),
                Text(
                  style.specialName,
                  maxLines: 1,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, this.color);

  final String label;
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Row(
        children: [
          SizedBox(
            width: 44,
            child: Text(
              label,
              style: const TextStyle(
                color: Colors.white54,
                fontSize: 9,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Container(
                height: 6,
                color: Colors.white12,
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: value.clamp(0.1, 1.0),
                  child: Container(color: color),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A fighter standing in their idle pose, swaying a little.
class _Preview extends CustomPainter {
  _Preview(this.index, this.color, this.clock) : super(repaint: clock);

  final int index;
  final Color color;
  final Animation<double> clock;

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.height / 0.78, size.width / 0.5);
    canvas.save();
    canvas.translate(size.width / 2, size.height * 0.94);
    FighterPainter.paintFigure(
      canvas,
      FighterDraw(
        seat: 0,
        x: 0,
        y: 0,
        face: 1,
        state: 'idle',
        move: '',
        t: 0,
        vx: 0,
        crouch: false,
        style: index,
        color: color,
      ),
      s,
      clock.value * 8,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Preview old) => old.index != index || old.color != color;
}
