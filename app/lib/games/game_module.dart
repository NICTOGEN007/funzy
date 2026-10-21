import 'package:flutter/widgets.dart';
import 'package:funzy_core/funzy_core.dart';

/// Pairs a game's rules (pure Dart, host-side) with its Flutter view.
class GameModule {
  const GameModule({
    required this.definition,
    required this.cardColor,
    required this.accent,
    required this.buildArt,
    required this.buildView,
    this.badge,
    this.landscape = false,
    this.buildLobbyOptions,
  });

  final GameDefinition definition;

  /// Flat background of the game's lobby card.
  final Color cardColor;

  /// Colours the card's title and underline; it must read on [cardColor].
  final Color accent;

  /// Paints the card's artwork. [t] loops from 0 to 1 so the art can move a
  /// little; it stands still when the system asks for reduced motion.
  final CustomPainter Function(Animation<double> t) buildArt;

  /// A sticker on the card, e.g. `NEW!`.
  final String? badge;

  /// Phones turn sideways while this game is on screen.
  final bool landscape;

  final Widget Function(BuildContext context, GameSession session) buildView;

  /// Match settings shown in the lobby once this game is picked (everyone
  /// sees them; only the host's taps do anything). Null for games with none.
  final Widget Function(BuildContext context, RoomClient client)?
  buildLobbyOptions;
}
