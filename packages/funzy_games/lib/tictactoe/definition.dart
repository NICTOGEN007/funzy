import 'package:funzy_core/funzy_core.dart';

import 'logic.dart';

class TicTacToe extends GameDefinition {
  const TicTacToe();

  @override
  String get id => 'tictactoe';
  @override
  String get name => 'Tic-Tac-Toe';
  @override
  int get minPlayers => 2;
  @override
  int get maxPlayers => 2;
  @override
  SyncMode get syncMode => SyncMode.turnBased;

  @override
  GameLogic createLogic(
    List<PlayerInfo> players,
    int seed,
    Map<String, dynamic> options,
  ) =>
      TicTacToeLogic(players, seed);
}
