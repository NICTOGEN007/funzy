import 'dart:math';

import 'package:funzy_core/funzy_core.dart';

import 'battleship_bot.dart';
import 'checkers_bot.dart';
import 'chess_bot.dart';
import 'connect4_bot.dart';
import 'dotsboxes_bot.dart';
import 'fighter_bot.dart';
import 'hockey_bot.dart';
import 'ludo_bot.dart';
import 'memory_bot.dart';
import 'snakebattle_bot.dart';
import 'snakesladders_bot.dart';
import 'tictactoe_bot.dart';
import 'tugofwar_bot.dart';

/// The brain that plays [gameId] at [difficulty], or null if no bot has been
/// written for that game yet.
BotBrain? createBot(String gameId, Difficulty difficulty, [Random? random]) =>
    switch (gameId) {
      'tictactoe' => TicTacToeBot(difficulty, random),
      'connect4' => Connect4Bot(difficulty, random),
      'battleship' => BattleshipBot(difficulty, random),
      'checkers' => CheckersBot(difficulty, random),
      'chess' => ChessBot(difficulty, random),
      'dotsboxes' => DotsBoxesBot(difficulty, random),
      'memory' => MemoryBot(difficulty, random),
      'fighters' => FighterBot(difficulty, random),
      'hockey' => HockeyBot(difficulty, random),
      'ludo' => LudoBot(difficulty, random),
      'snakebattle' => SnakeBattleBot(difficulty, random),
      'snakesladders' => SnakesLaddersBot(difficulty, random),
      'tugofwar' => TugOfWarBot(difficulty, random),
      _ => null,
    };

/// Whether a bot exists for [gameId].
bool hasBot(String gameId) => createBot(gameId, Difficulty.easy) != null;

/// Games where how well the bot plays can vary. Snakes & Ladders is only a
/// die roll, so there is nothing for a difficulty to change.
bool botHasDifficulty(String gameId) => gameId != 'snakesladders';
