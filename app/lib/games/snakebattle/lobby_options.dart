import 'package:flutter/material.dart';
import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';

import '../../audio/sfx.dart';
import '../../ui/bounce.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

const _roundChoices = [1, 2, 3];
const _speedNames = ['Chill', 'Normal', 'Fast'];

String _roundsLabel(int n) => n == 1 ? 'Single round' : 'First to $n';

/// Lobby settings for Snake Battle: how many rounds win the match and how
/// fast the snakes move. The host edits; everyone else sees it update.
class SnakeBattleLobbyOptions extends StatelessWidget {
  const SnakeBattleLobbyOptions({super.key, required this.client});

  final RoomClient client;

  Widget _chips<T>({
    required List<T> values,
    required T selected,
    required String Function(T) label,
    required String keyPrefix,
    required Map<String, dynamic> Function(T) change,
  }) {
    final isHost = client.isHost;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final v in values)
          Bounce(
            enabled: isHost,
            sound: Sfx.select,
            child: ChoiceChip(
              key: ValueKey('$keyPrefix-$v'),
              label: Text(label(v)),
              selected: selected == v,
              showCheckmark: false,
              selectedColor: FunzyColors.primary,
              labelStyle: TextStyle(
                fontWeight: FontWeight.w700,
                color: selected == v ? FunzyColors.onAccent : FunzyColors.ink,
              ),
              onSelected: isHost ? (_) => client.setOptions(change(v)) : null,
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final rounds = switch (client.options['roundsToWin']) {
      final int n when n >= 1 && n <= 5 => n,
      _ => 2,
    };
    final speed = switch (client.options['speed']) {
      final int n when n >= 0 && n < _speedNames.length => n,
      _ => SnakeArena.defaultSpeed,
    };

    return FunzyCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Match',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          const SizedBox(height: 10),
          _chips<int>(
            values: _roundChoices,
            selected: rounds,
            label: _roundsLabel,
            keyPrefix: 'rounds',
            change: (n) => {'roundsToWin': n},
          ),
          const SizedBox(height: 18),
          const Text(
            'Speed',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          const SizedBox(height: 10),
          _chips<int>(
            values: const [0, 1, 2],
            selected: speed,
            label: (n) => _speedNames[n],
            keyPrefix: 'speed',
            change: (n) => {'speed': n},
          ),
          const SizedBox(height: 14),
          const Text(
            'Last snake alive wins the round. If the 90 second clock runs '
            'out, the longest snake wins. Apples make you longer.',
            style: TextStyle(color: FunzyColors.textMuted, fontSize: 13),
          ),
        ],
      ),
    );
  }
}
