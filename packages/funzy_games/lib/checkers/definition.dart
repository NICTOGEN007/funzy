import 'package:funzy_core/funzy_core.dart';

import 'logic.dart';

class Checkers extends GameDefinition {
  const Checkers();

  @override
  String get id => 'checkers';
  @override
  String get name => 'Checkers';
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
      CheckersLogic(players, seed);
}
