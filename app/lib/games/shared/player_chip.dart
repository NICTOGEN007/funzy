import 'package:flutter/material.dart';
import 'package:funzy_core/funzy_core.dart';

import '../../ui/theme.dart';

/// A rounded name tag: a colour dot, the name and an optional score. The
/// player whose turn it is gets a ring in their colour.
class PlayerChip extends StatelessWidget {
  const PlayerChip({
    super.key,
    required this.name,
    required this.color,
    this.active = false,
    this.score,
    this.dim = false,
  });

  final String name;
  final Color color;
  final bool active;
  final int? score;

  /// Greyed out (left the game, or out of the running).
  final bool dim;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: active ? color.withValues(alpha: 0.2) : FunzyColors.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: active ? color : Colors.transparent,
          width: 2,
        ),
      ),
      child: Opacity(
        opacity: dim ? 0.4 : 1,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                name,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (score != null) ...[
              const SizedBox(width: 8),
              Text(
                '$score',
                key: ValueKey('score-$name'),
                style: funzyDisplay(size: 18, color: color),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// "You" for the local player, otherwise their room name.
String playerLabel(GameSession session, String id) {
  final name = session.player(id)?.name ?? 'Player';
  return id == session.localPlayerId ? 'You' : name;
}
