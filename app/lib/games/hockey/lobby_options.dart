import 'package:flutter/material.dart';
import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';

import '../../audio/sfx.dart';
import '../../ui/bounce.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import 'painter.dart';

const _pointChoices = [3, 5, 7, 10];

/// Lobby settings for Glow Hockey: how many goals win, and who plays where.
/// The host edits; everyone else watches the same thing update.
class HockeyLobbyOptions extends StatefulWidget {
  const HockeyLobbyOptions({super.key, required this.client});

  final RoomClient client;

  @override
  State<HockeyLobbyOptions> createState() => _HockeyLobbyOptionsState();
}

class _HockeyLobbyOptionsState extends State<HockeyLobbyOptions> {
  int? _selected; // seat waiting to be swapped

  RoomClient get _client => widget.client;

  void _tapSeat(HockeySeats seats, int seat) {
    final from = _selected;
    if (from == null) {
      setState(() => _selected = seat);
    } else if (from == seat) {
      setState(() => _selected = null);
    } else {
      _client.setOptions({'seats': seats.swapped(from, seat)});
      setState(() => _selected = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isHost = _client.isHost;
    final target = switch (_client.options['pointsToWin']) {
      final int n when n >= 1 => n,
      _ => 7,
    };
    final players = _client.players;
    final seats = HockeySeats.resolve([
      for (final p in players) p.id,
    ], _client.options['seats']);
    final playable = players.length == 2 || players.length == 4;

    return FunzyCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'First to',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final n in _pointChoices)
                Bounce(
                  enabled: isHost,
                  sound: Sfx.select,
                  child: ChoiceChip(
                    key: ValueKey('goals-$n'),
                    label: Text('$n goals'),
                    selected: target == n,
                    showCheckmark: false,
                    selectedColor: FunzyColors.primary,
                    labelStyle: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: target == n
                          ? FunzyColors.onAccent
                          : FunzyColors.ink,
                    ),
                    onSelected: isHost
                        ? (_) => _client.setOptions({'pointsToWin': n})
                        : null,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            playable && seats.doubles ? 'Teams (2 vs 2)' : 'Teams (1 vs 1)',
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          const SizedBox(height: 10),
          if (!playable)
            const Text(
              'Glow Hockey is 1 vs 1 or 2 vs 2. Teams show up once there are 2 or 4 players.',
              style: TextStyle(color: FunzyColors.textMuted),
            )
          else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final team in [0, 1]) ...[
                  if (team == 1) const SizedBox(width: 10),
                  Expanded(child: _team(team, seats, isHost)),
                ],
              ],
            ),
            if (isHost) ...[
              const SizedBox(height: 10),
              Text(
                _selected == null
                    ? 'Tap a player, then another to swap seats.'
                    : 'Now tap who to swap with.',
                style: const TextStyle(
                  color: FunzyColors.textMuted,
                  fontSize: 13,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _team(int team, HockeySeats seats, bool isHost) {
    final color = hockeyTeamColor(team);
    final firstSeat = seats.doubles ? team * 2 : team;
    final count = seats.doubles ? 2 : 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${hockeyTeamName(team)} team',
          style: TextStyle(
            color: color,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.4,
          ),
        ),
        const SizedBox(height: 6),
        for (var i = 0; i < count; i++)
          _seat(
            seats,
            firstSeat + i,
            color,
            isHost,
            role: !seats.doubles
                ? null
                : seats.isDefender(firstSeat + i)
                ? 'Defender'
                : 'Attacker',
          ),
      ],
    );
  }

  Widget _seat(
    HockeySeats seats,
    int seat,
    Color color,
    bool isHost, {
    String? role,
  }) {
    final id = seats.ids[seat];
    final name =
        _client.players.firstWhere((p) => p.id == id).name +
        (id == _client.playerId ? ' (you)' : '');
    final picked = _selected == seat;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: picked ? color.withValues(alpha: 0.28) : FunzyColors.surfaceHigh,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          key: ValueKey('seat-$seat'),
          borderRadius: BorderRadius.circular(14),
          onTap: isHost ? () => _tapSeat(seats, seat) : null,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: picked ? color : Colors.transparent,
                width: 2,
              ),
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
                      if (role != null)
                        Text(
                          role,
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
          ),
        ),
      ),
    );
  }
}
