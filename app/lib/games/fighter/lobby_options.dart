import 'package:flutter/material.dart';
import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';

import '../../audio/sfx.dart';
import '../../ui/bounce.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import 'painter.dart';

const _roundChoices = [1, 2, 3];

String _roundsLabel(int n) => switch (n) {
  1 => 'Single round',
  2 => 'Best of 3',
  _ => 'Best of 5',
};

/// Lobby settings for Funzy Fighters: how many rounds win, and who stands on
/// which side. The host edits; everyone else sees it update.
class FighterLobbyOptions extends StatelessWidget {
  const FighterLobbyOptions({super.key, required this.client});

  final RoomClient client;

  @override
  Widget build(BuildContext context) {
    final isHost = client.isHost;
    final rounds = switch (client.options['roundsToWin']) {
      final int n when n >= 1 && n <= 5 => n,
      _ => 2,
    };
    final players = client.players;
    final order = FighterLogic.seatOrder([
      for (final p in players) p.id,
    ], client.options['seats']);

    return FunzyCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Match',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final n in _roundChoices)
                Bounce(
                  enabled: isHost,
                  sound: Sfx.select,
                  child: ChoiceChip(
                    key: ValueKey('rounds-$n'),
                    label: Text(_roundsLabel(n)),
                    selected: rounds == n,
                    showCheckmark: false,
                    selectedColor: FunzyColors.primary,
                    labelStyle: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: rounds == n
                          ? FunzyColors.onAccent
                          : FunzyColors.ink,
                    ),
                    onSelected: isHost
                        ? (_) => client.setOptions({'roundsToWin': n})
                        : null,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          const Text(
            'Sides',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          const SizedBox(height: 10),
          if (order.length != 2)
            const Text(
              'Funzy Fighters is a 1 vs 1. Sides show up once there are exactly 2 players.',
              style: TextStyle(color: FunzyColors.textMuted),
            )
          else ...[
            Row(
              children: [
                for (final seat in [0, 1]) ...[
                  if (seat == 1) const SizedBox(width: 10),
                  Expanded(child: _side(seat, order[seat], players)),
                ],
              ],
            ),
            if (isHost) ...[
              const SizedBox(height: 10),
              TextButton.icon(
                key: const ValueKey('swap-sides'),
                onPressed: () => client.setOptions({
                  'seats': [order[1], order[0]],
                }),
                icon: const Icon(Icons.swap_horiz_rounded),
                label: const Text('Swap sides'),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _side(int seat, String id, List<PlayerInfo> players) {
    final color = fighterColor(seat);
    final name =
        players.firstWhere((p) => p.id == id).name +
        (id == client.playerId ? ' (you)' : '');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: FunzyColors.surfaceHigh,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.6), width: 2),
      ),
      child: Row(
        children: [
          PlayerAvatar(name: name, color: color, size: 28),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  seat == 0 ? 'Left side' : 'Right side',
                  style: const TextStyle(
                    color: FunzyColors.textMuted,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
