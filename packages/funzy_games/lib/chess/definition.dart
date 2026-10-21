import 'package:funzy_core/funzy_core.dart';

import 'logic.dart';

class Chess extends GameDefinition {
  const Chess();

  @override
  String get id => 'chess';
  @override
  String get name => 'Chess';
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
      ChessLogic(players, seed);
}
