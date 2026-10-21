import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:funzy_core/funzy_core.dart';

import '../audio/sfx.dart';
import '../games/registry.dart';
import '../ui/bounce.dart';
import '../ui/clay.dart';
import '../ui/orientation_lock.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'game_tile.dart';
import 'room_controller.dart';

/// Shows whichever stage the room is in: lobby, game or closed.
class RoomScreen extends StatelessWidget {
  const RoomScreen({super.key, required this.controller});

  final RoomController controller;

  Future<void> _confirmLeave(BuildContext context) async {
    final isHost = controller.client.isHost;
    final solo = controller.isSolo;
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(solo ? 'Quit this game?' : 'Leave room?'),
        content: Text(
          solo
              ? 'The match against the bots ends.'
              : isHost
              ? 'You are the host, so this closes the room for everyone.'
              : 'You will drop out of the room.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(solo ? 'Keep playing' : 'Stay'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(solo ? 'Quit' : 'Leave'),
          ),
        ],
      ),
    );
    if (leave == true && context.mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final client = controller.client;
        final closed = client.isClosed;
        return PopScope(
          canPop: closed,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _confirmLeave(context);
          },
          child: closed
              ? FunzyScaffold(body: _Closed(reason: client.closedReason!))
              : client.session != null
              ? FunzyScaffold(
                  // Sideways on a phone every pixel of height goes to the game.
                  toolbarHeight:
                      gameById(client.session!.gameId)?.landscape == true &&
                          MediaQuery.orientationOf(context) ==
                              Orientation.landscape
                      ? 44
                      : null,
                  title: gameById(client.session!.gameId)?.definition.name,
                  leading: IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => _confirmLeave(context),
                  ),
                  actions: const [_MuteButton()],
                  body: _GameStage(controller: controller),
                )
              : _Lobby(
                  controller: controller,
                  onLeave: () => _confirmLeave(context),
                ),
        );
      },
    );
  }
}

class _Closed extends StatelessWidget {
  const _Closed({required this.reason});

  final String reason;

  @override
  Widget build(BuildContext context) {
    final message = switch (reason) {
      'host_left' => 'The host left the room.',
      'left' => 'You left the room.',
      _ => 'You were disconnected from the room.',
    };
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.wifi_off_rounded,
              size: 56,
              color: FunzyColors.textMuted,
            ),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 24),
            Bounce(
              sound: Sfx.back,
              child: FilledButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Back to home'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Lobby extends StatelessWidget {
  const _Lobby({required this.controller, required this.onLeave});

  final RoomController controller;
  final VoidCallback onLeave;

  /// Why the host can't start yet, or null when they can.
  String? _blocker(RoomClient client) {
    final def = gameById(client.pickedGameId)?.definition;
    if (def == null) return 'Pick a game to start';
    final n = client.players.length;
    if (n < def.minPlayers) {
      return 'Waiting for players ($n/${def.minPlayers})';
    }
    if (!def.acceptsPlayerCount(n)) {
      return '${def.name} needs ${def.playerCountHint}';
    }
    final waiting = client.players.where((p) => !p.isHost && !p.ready).length;
    if (waiting > 0) {
      return 'Waiting for $waiting ${waiting == 1 ? 'player' : 'players'} to get ready';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final client = controller.client;
    final me = client.playerId;
    final isHost = client.isHost;
    final error = client.lastError?['message'] as String?;
    final blocker = isHost ? _blocker(client) : null;
    final amReady = client.players.any((p) => p.id == me && p.ready);

    return FunzyScaffold(
      title: 'Room',
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_rounded),
        onPressed: onLeave,
      ),
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (isHost) ...[
            if (blocker != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  blocker,
                  style: const TextStyle(color: FunzyColors.textMuted),
                ),
              ),
            // The start fanfare plays when the game actually begins.
            Bounce(
              enabled: blocker == null,
              sound: null,
              child: FilledButton.icon(
                onPressed: blocker == null ? client.startGame : null,
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Start game'),
              ),
            ),
          ] else ...[
            if (!amReady)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  'Tap ready when you want to play',
                  style: TextStyle(color: FunzyColors.textMuted),
                ),
              ),
            amReady
                ? Bounce(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: FunzyColors.mint,
                        foregroundColor: FunzyColors.onAccent,
                      ),
                      onPressed: () => client.setReady(false),
                      icon: const Icon(Icons.check_rounded),
                      label: const Text("You're ready"),
                    ),
                  )
                : Bounce(
                    sound: Sfx.ready,
                    child: FilledButton(
                      onPressed: () => client.setReady(true),
                      child: const Text("I'm ready"),
                    ),
                  ),
          ],
        ],
      ),
      body: Column(
        children: [
          _StatusBanner(client: client, serverLost: controller.relayLost),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              children: [
                _CodeCard(
                  code: client.code ?? '------',
                  hint: isHost
                      ? (controller.relay != null
                            ? 'Share this code. Friends can join from anywhere'
                            : 'Friends on this Wi-Fi can find your room or '
                                  'join with this code')
                      : null,
                ),
                SectionLabel('Players (${client.players.length})'),
                for (final (i, p) in client.players.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: FunzyCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          PlayerAvatar(
                            name: p.name,
                            color: FunzyColors.player(i),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              p.id == me ? '${p.name} (you)' : p.name,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (p.isHost)
                            const _Badge(label: 'Host', color: FunzyColors.gold)
                          else if (p.ready)
                            const _Badge(
                              label: 'Ready',
                              color: FunzyColors.markO,
                            )
                          else
                            const _Badge(
                              label: 'Not ready',
                              color: FunzyColors.surfaceHigh,
                            ),
                        ],
                      ),
                    ),
                  ),
                SectionLabel(isHost ? 'Choose a game' : 'Game'),
                GridView.count(
                  crossAxisCount: 2,
                  mainAxisSpacing: 14,
                  crossAxisSpacing: 14,
                  childAspectRatio: 0.8,
                  // The lobby page scrolls; the grid just takes the room it needs.
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    for (final (i, g) in games.indexed)
                      GameTile(
                        name: g.definition.name,
                        hint: g.definition.playerCountHint,
                        cardColor: g.cardColor,
                        accent: g.accent,
                        buildArt: g.buildArt,
                        badge: g.badge,
                        index: i,
                        count: games.length,
                        selected: client.pickedGameId == g.definition.id,
                        onTap: isHost
                            ? () => client.pickGame(g.definition.id)
                            : null,
                      ),
                  ],
                ),
                if (gameById(client.pickedGameId)?.buildLobbyOptions
                    case final build?) ...[
                  const SectionLabel('Match settings'),
                  build(context, client),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CodeCard extends StatelessWidget {
  const _CodeCard({required this.code, this.hint});

  final String code;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return FunzyCard(
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
      onTap: () {
        Clipboard.setData(ClipboardData(text: code));
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(content: Text('Room code copied')));
      },
      child: Column(
        children: [
          const Text(
            'Room code',
            style: TextStyle(
              color: FunzyColors.textMuted,
              fontSize: 14,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: 6),
          Text(code, style: funzyDisplay(size: 46, letterSpacing: 8)),
          if (hint != null) ...[
            const SizedBox(height: 6),
            Text(
              hint!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: FunzyColors.textMuted,
                fontSize: 13,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Clay(
      color: color,
      radius: 20,
      depth: 3,
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
      child: Text(
        label,
        style: const TextStyle(
          color: FunzyColors.onAccent,
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _GameStage extends StatelessWidget {
  const _GameStage({required this.controller});

  final RoomController controller;

  @override
  Widget build(BuildContext context) {
    final client = controller.client;
    final session = client.session!;
    final module = gameById(session.gameId);
    final result = session.result;

    final stage = LayoutBuilder(
      builder: (context, box) {
        // On a short screen the board matters more than the win tally.
        final showScores = box.maxHeight >= 560;
        return Column(
          children: [
            _StatusBanner(client: client, serverLost: controller.relayLost),
            if (showScores)
              _Scoreboard(
                session: session,
                scores: controller.scores,
                offline: {
                  for (final p in client.players)
                    if (!p.connected) p.id,
                },
              ),
            Expanded(
              child: module == null
                  ? const Center(child: Text('This game is not installed.'))
                  // A new round (rematch) is a new session: key the view on it so
                  // no widget state from the previous game carries over.
                  : KeyedSubtree(
                      key: ValueKey('${session.gameId}#${session.round}'),
                      child: module.buildView(context, session),
                    ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOut,
              child: result == null
                  ? const SizedBox(width: double.infinity)
                  : _ResultPanel(
                      client: client,
                      session: session,
                      solo: controller.isSolo,
                    ),
            ),
          ],
        );
      },
    );
    return module?.landscape == true
        ? LandscapeLock(locked: result == null, child: stage)
        : stage;
  }
}

class _Scoreboard extends StatelessWidget {
  const _Scoreboard({
    required this.session,
    required this.scores,
    required this.offline,
  });

  final GameSession session;
  final Map<String, int> scores;
  final Set<String> offline;

  @override
  Widget build(BuildContext context) {
    // Up to eight players: wrap onto a second line rather than overflow.
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        runSpacing: 6,
        children: [
          for (final (i, p) in session.players.indexed)
            Opacity(
              opacity: offline.contains(p.id) ? 0.35 : 1,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PlayerAvatar(
                    name: p.name,
                    color: FunzyColors.player(i),
                    size: 28,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${scores[p.id] ?? 0}',
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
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

class _ResultPanel extends StatelessWidget {
  const _ResultPanel({
    required this.client,
    required this.session,
    required this.solo,
  });

  final RoomClient client;
  final GameSession session;

  /// Playing the bots: "back" goes to the picker, not a room lobby.
  final bool solo;

  @override
  Widget build(BuildContext context) {
    final result = session.result!;
    final me = session.localPlayerId;
    final won = result.winners.contains(me);

    final (title, subtitle, color) = result.winners.isEmpty
        ? result.reason == 'player_left'
              ? ('Game ended', 'A player left the room', FunzyColors.textMuted)
              : ("It's a draw", 'Nobody wins this one', FunzyColors.textMuted)
        : won
        ? ('You won!', 'Nice one', FunzyColors.gold)
        : (
            '${session.player(result.winners.first)?.name ?? 'Opponent'} won',
            'Better luck next time',
            FunzyColors.markX,
          );

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      child: FunzyCard(
        borderColor: color,
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Text(
              title,
              style: funzyDisplay(
                size: 32,
                color: FunzyColors.deep(color),
                letterSpacing: 0.4,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: const TextStyle(color: FunzyColors.textMuted),
            ),
            const SizedBox(height: 16),
            if (client.isHost) ...[
              Bounce(
                sound: null, // the start fanfare plays when the game begins
                child: FilledButton.icon(
                  onPressed: client.rematch,
                  icon: const Icon(Icons.replay_rounded),
                  label: const Text('Rematch'),
                ),
              ),
              const SizedBox(height: 10),
              Bounce(
                sound: Sfx.back,
                child: OutlinedButton(
                  onPressed: solo
                      ? () => Navigator.of(context).maybePop()
                      : client.returnToLobby,
                  child: Text(solo ? 'Pick another game' : 'Back to lobby'),
                ),
              ),
            ] else
              const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 12),
                  Text(
                    'Waiting for the host...',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Tells the player when their own or someone else's connection is down.
class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.client, this.serverLost = false});

  final RoomClient client;

  /// The host lost their link to the online server (see
  /// [RoomController.relayLost]).
  final bool serverLost;

  @override
  Widget build(BuildContext context) {
    final offline = client.players.where((p) => !p.connected).toList();
    final String? text = serverLost
        ? 'Lost the connection to the online server. Friends can no longer '
              'reach this room.'
        : client.reconnecting
        ? 'Connection lost. Reconnecting...'
        : offline.isEmpty
        ? null
        : '${offline.map((p) => p.name).join(', ')} lost connection. '
              'Waiting for them to come back...';
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      child: text == null
          ? const SizedBox(width: double.infinity)
          : Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(20, 4, 20, 4),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: FunzyColors.gold.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: FunzyColors.ink,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      text,
                      style: const TextStyle(
                        color: FunzyColors.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

/// Speaker toggle for game sound effects.
class _MuteButton extends StatelessWidget {
  const _MuteButton();

  @override
  Widget build(BuildContext context) {
    final sfx = SfxService.instance;
    return ValueListenableBuilder<bool>(
      valueListenable: sfx.muted,
      builder: (context, muted, _) => IconButton(
        tooltip: muted ? 'Sound off' : 'Sound on',
        icon: Icon(muted ? Icons.volume_off_rounded : Icons.volume_up_rounded),
        onPressed: () => sfx.muted.value = !muted,
      ),
    );
  }
}
