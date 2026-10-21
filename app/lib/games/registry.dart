import 'package:flutter/material.dart';
import 'package:funzy_games/funzy_games.dart';

import '../ui/theme.dart';
import 'game_module.dart';
import 'battleship/card_art.dart';
import 'battleship/view.dart';
import 'checkers/card_art.dart';
import 'checkers/view.dart';
import 'chess/card_art.dart';
import 'chess/view.dart';
import 'tugofwar/card_art.dart';
import 'tugofwar/view.dart';
import 'connect4/card_art.dart';
import 'connect4/view.dart';
import 'dotsboxes/card_art.dart';
import 'dotsboxes/view.dart';
import 'ludo/card_art.dart';
import 'ludo/view.dart';
import 'memory/card_art.dart';
import 'memory/lobby_options.dart';
import 'memory/view.dart';
import 'fighter/card_art.dart';
import 'fighter/lobby_options.dart';
import 'fighter/view.dart';
import 'hockey/card_art.dart';
import 'hockey/lobby_options.dart';
import 'hockey/view.dart';
import 'snakebattle/card_art.dart';
import 'snakebattle/lobby_options.dart';
import 'snakebattle/view.dart';
import 'snakesladders/card_art.dart';
import 'snakesladders/view.dart';
import 'tictactoe/card_art.dart';
import 'tictactoe/view.dart';

/// Adding a game = its rules in `packages/funzy_games`, its view under
/// `games/<id>/`, and one line here.
final games = <GameModule>[
  GameModule(
    definition: const TicTacToe(),
    cardColor: Color(0xFFF8EFDD),
    accent: Color(0xFFE8336F),
    buildArt: TicTacToeArt.new,
    buildView: (context, session) => TicTacToeView(session: session),
  ),
  GameModule(
    definition: const SnakesLadders(),
    cardColor: Color(0xFFBDE5F8),
    accent: Color(0xFF1E6FD9),
    buildArt: SnakesLaddersArt.new,
    buildView: (context, session) => SnakesLaddersView(session: session),
  ),
  GameModule(
    definition: const GlowHockey(),
    cardColor: Color(0xFF101A3A),
    accent: FunzyColors.markO,
    buildArt: HockeyArt.new,
    buildView: (context, session) => HockeyView(session: session),
    buildLobbyOptions: (context, client) => HockeyLobbyOptions(client: client),
  ),
  GameModule(
    definition: const Fighters(),
    cardColor: Color(0xFFFFC93C),
    accent: FighterArt.ink,
    buildArt: FighterArt.new,
    landscape: true,
    buildView: (context, session) => FighterView(session: session),
    buildLobbyOptions: (context, client) => FighterLobbyOptions(client: client),
  ),
  GameModule(
    definition: const SnakeBattle(),
    cardColor: Color(0xFF1E1236),
    accent: FunzyColors.primary,
    buildArt: SnakeBattleArt.new,
    buildView: (context, session) => SnakeBattleView(session: session),
    buildLobbyOptions: (context, client) =>
        SnakeBattleLobbyOptions(client: client),
  ),
  GameModule(
    definition: const Connect4(),
    cardColor: Color(0xFFE5DAFF),
    accent: Color(0xFF3B2A9E),
    buildArt: Connect4Art.new,
    buildView: (context, session) => Connect4View(session: session),
  ),
  GameModule(
    definition: const DotsBoxes(),
    cardColor: Color(0xFFFFC2D9),
    accent: DotsBoxesArt.ink,
    buildArt: DotsBoxesArt.new,
    buildView: (context, session) => DotsBoxesView(session: session),
  ),
  GameModule(
    definition: const MemoryMatch(),
    cardColor: Color(0xFFB8F0D0),
    accent: MemoryArt.ink,
    buildArt: MemoryArt.new,
    buildView: (context, session) => MemoryView(session: session),
    buildLobbyOptions: (context, client) => MemoryLobbyOptions(client: client),
  ),
  GameModule(
    definition: const Ludo(),
    cardColor: Color(0xFFFF9F5A),
    accent: LudoArt.ink,
    buildArt: LudoArt.new,
    buildView: (context, session) => LudoView(session: session),
  ),
  GameModule(
    definition: const Checkers(),
    cardColor: Color(0xFFFFD9B3),
    accent: CheckersArt.ink,
    buildArt: CheckersArt.new,
    badge: 'NEW!',
    buildView: (context, session) => CheckersView(session: session),
  ),
  GameModule(
    definition: const Chess(),
    cardColor: Color(0xFF3B2A7A),
    accent: ChessArt.ink,
    buildArt: ChessArt.new,
    badge: 'NEW!',
    buildView: (context, session) => ChessView(session: session),
  ),
  GameModule(
    definition: const Battleship(),
    cardColor: Color(0xFF2EC4B6),
    accent: BattleshipArt.ink,
    buildArt: BattleshipArt.new,
    badge: 'NEW!',
    buildView: (context, session) => BattleshipView(session: session),
  ),
  GameModule(
    definition: const TugOfWarGame(),
    cardColor: Color(0xFFC6F432),
    accent: TugOfWarArt.ink,
    buildArt: TugOfWarArt.new,
    badge: 'NEW!',
    buildView: (context, session) => TugOfWarView(session: session),
  ),
];

GameModule? gameById(String? id) {
  for (final g in games) {
    if (g.definition.id == id) return g;
  }
  return null;
}
