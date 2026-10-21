import 'package:flutter/material.dart';
import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart' show botHasDifficulty, hasBot;

import '../audio/sfx.dart';
import '../games/game_module.dart';
import '../games/registry.dart';
import '../settings/app_settings.dart';
import '../ui/bounce.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'game_tile.dart';
import 'room_controller.dart';
import 'room_screen.dart';

/// Play against the computer, with no network: pick a game, press Play, then
/// say how hard the bots are and how many there are. It is an ordinary room that only
/// this device is in, so the games work exactly as they do with friends.
class SoloScreen extends StatefulWidget {
  const SoloScreen({super.key, required this.playerName});

  final String playerName;

  @override
  State<SoloScreen> createState() => _SoloScreenState();
}

class _SoloScreenState extends State<SoloScreen> {
  RoomController? _controller;
  String? _gameId;
  Difficulty _difficulty = AppSettings.instance.difficulty;
  int _opponents = 1;
  bool _busy = false;

  /// The games that have a bot written for them.
  final _playable = [
    for (final g in games)
      if (hasBot(g.definition.id)) g,
  ];

  @override
  void initState() {
    super.initState();
    RoomController.solo(name: widget.playerName).then((c) {
      if (!mounted) return c.dispose();
      setState(() => _controller = c);
    });
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  /// How many bots a game can be played with (each game has its own player
  /// limits; the human takes one seat).
  List<int> _opponentCounts(GameDefinition def) => [
    for (var n = 1; n < def.maxPlayers; n++)
      if (def.acceptsPlayerCount(n + 1)) n,
  ];

  String _hint(GameDefinition def) {
    final counts = _opponentCounts(def);
    return counts.length == 1
        ? 'vs ${counts.first} bot'
        : 'vs ${counts.first}-${counts.last} bots';
  }

  void _pick(GameModule g) {
    final counts = _opponentCounts(g.definition);
    setState(() {
      _gameId = g.definition.id;
      if (!counts.contains(_opponents)) _opponents = counts.first;
    });
    _controller!.client.pickGame(g.definition.id);
  }

  /// Play asks how the match should go, then starts it.
  Future<void> _play() async {
    final controller = _controller;
    final module = gameById(_gameId);
    if (controller == null || module == null || _busy) return;
    final choice = await showModalBottomSheet<(Difficulty, int)>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _SetupSheet(
        module: module,
        controller: controller,
        counts: _opponentCounts(module.definition),
        difficulty: _difficulty,
        opponents: _opponents,
      ),
    );
    if (choice == null || !mounted) return;
    final (difficulty, opponents) = choice;
    setState(() {
      _difficulty = difficulty;
      _opponents = opponents;
    });
    await _start(controller, module.definition.id);
  }

  Future<void> _start(RoomController controller, String id) async {
    setState(() => _busy = true);
    try {
      await controller.startVsBots(
        gameId: id,
        difficulty: _difficulty,
        count: _opponents,
      );
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => RoomScreen(controller: controller),
        ),
      );
      // Back from the match: the room is free for another.
      if (mounted && controller.client.phase != 'lobby') {
        controller.client.returnToLobby();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Couldn't start the game. Try again.")),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final module = gameById(_gameId);
    return FunzyScaffold(
      title: 'Play vs AI',
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_rounded),
        onPressed: () => Navigator.of(context).maybePop(),
      ),
      bottom: Bounce(
        enabled: module != null && !_busy,
        sound: Sfx.select,
        child: FilledButton.icon(
          key: const Key('soloPlay'),
          onPressed: module == null || _busy ? null : _play,
          icon: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.play_arrow_rounded),
          label: Text(module == null ? 'Pick a game' : 'Play'),
        ),
      ),
      body: controller == null
          ? const Center(child: CircularProgressIndicator())
          : ListenableBuilder(
              listenable: controller,
              builder: (context, _) => ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                children: [
                  const SectionLabel('Pick a game'),
                  GridView.count(
                    crossAxisCount: 2,
                    mainAxisSpacing: 14,
                    crossAxisSpacing: 14,
                    childAspectRatio: 0.8,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    children: [
                      for (final (i, g) in _playable.indexed)
                        GameTile(
                          name: g.definition.name,
                          hint: _hint(g.definition),
                          cardColor: g.cardColor,
                          accent: g.accent,
                          buildArt: g.buildArt,
                          badge: g.badge,
                          index: i,
                          count: _playable.length,
                          selected: _gameId == g.definition.id,
                          onTap: () => _pick(g),
                        ),
                    ],
                  ),
                ],
              ),
            ),
    );
  }
}

/// What Play asks before starting: how hard the bots are, how many there are,
/// and the game's own match settings. Pops `(difficulty, opponents)`.
class _SetupSheet extends StatefulWidget {
  const _SetupSheet({
    required this.module,
    required this.controller,
    required this.counts,
    required this.difficulty,
    required this.opponents,
  });

  final GameModule module;
  final RoomController controller;

  /// How many bots this game can be played with.
  final List<int> counts;
  final Difficulty difficulty;
  final int opponents;

  @override
  State<_SetupSheet> createState() => _SetupSheetState();
}

class _SetupSheetState extends State<_SetupSheet> {
  late Difficulty _difficulty = widget.difficulty;
  late int _opponents = widget.counts.contains(widget.opponents)
      ? widget.opponents
      : widget.counts.first;

  Widget _chip({
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) => Bounce(
    sound: Sfx.select,
    child: ChoiceChip(
      key: key,
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      labelStyle: const TextStyle(
        fontWeight: FontWeight.w800,
        color: FunzyColors.ink,
      ),
      onSelected: (_) => onTap(),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final def = widget.module.definition;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(child: Text(def.name, style: funzyDisplay(size: 28))),
            if (widget.counts.length > 1) ...[
              const SectionLabel('How many bots?'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final n in widget.counts)
                    _chip(
                      key: ValueKey('ai-opp-$n'),
                      label: n == 1 ? '1 bot' : '$n bots',
                      selected: _opponents == n,
                      onTap: () => setState(() => _opponents = n),
                    ),
                ],
              ),
            ],
            const SectionLabel('How hard?'),
            if (!botHasDifficulty(def.id))
              const Text(
                'The die decides this one, so there is no difficulty to pick.',
                style: TextStyle(color: FunzyColors.textMuted),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final d in Difficulty.values)
                    _chip(
                      key: ValueKey('ai-${d.name}'),
                      label: d.label,
                      selected: _difficulty == d,
                      onTap: () => setState(() => _difficulty = d),
                    ),
                ],
              ),
            if (widget.module.buildLobbyOptions case final build?) ...[
              const SectionLabel('Match settings'),
              ListenableBuilder(
                listenable: widget.controller,
                builder: (context, _) =>
                    build(context, widget.controller.client),
              ),
            ],
            const SizedBox(height: 20),
            Bounce(
              sound: Sfx.select,
              child: FilledButton.icon(
                key: const Key('soloStart'),
                onPressed: () =>
                    Navigator.of(context).pop((_difficulty, _opponents)),
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Start'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
