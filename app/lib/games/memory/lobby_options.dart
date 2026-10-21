import 'package:flutter/material.dart';
import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';

import '../../audio/sfx.dart';
import '../../ui/bounce.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

/// The board sizes, named so they aren't mistaken for the AI's difficulty.
const _sizeNames = ['Small', 'Medium', 'Large'];

/// Lobby setting for Memory Match: how many cards. The host edits; everyone
/// else sees it update.
class MemoryLobbyOptions extends StatelessWidget {
  const MemoryLobbyOptions({super.key, required this.client});

  final RoomClient client;

  @override
  Widget build(BuildContext context) {
    final isHost = client.isHost;
    final selected = MemoryBoard.modes.indexOf(
      MemoryBoard.modeFor(client.options['mode']),
    );
    return FunzyCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Board size',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (i, mode) in MemoryBoard.modes.indexed)
                Bounce(
                  enabled: isHost,
                  sound: Sfx.select,
                  child: ChoiceChip(
                    key: ValueKey('mode-$i'),
                    label: Text('${_sizeNames[i]} · ${mode.cards} cards'),
                    selected: selected == i,
                    showCheckmark: false,
                    selectedColor: FunzyColors.primary,
                    labelStyle: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: selected == i
                          ? FunzyColors.onAccent
                          : FunzyColors.ink,
                    ),
                    onSelected: isHost
                        ? (_) => client.setOptions({'mode': i})
                        : null,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          const Text(
            'Every card is shown for a second, then they all turn down. '
            'Match pairs to score; a match lets you go again.',
            style: TextStyle(color: FunzyColors.textMuted, fontSize: 13),
          ),
        ],
      ),
    );
  }
}
