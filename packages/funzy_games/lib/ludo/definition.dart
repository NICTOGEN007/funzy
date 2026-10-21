import 'package:funzy_core/funzy_core.dart';

import 'logic.dart';

class Ludo extends GameDefinition {
  const Ludo();

  @override
  String get id => 'ludo';
  @override
  String get name => 'Ludo';
  @override
  int get minPlayers => 2;
  @override
  int get maxPlayers => 4;
  @override
  SyncMode get syncMode => SyncMode.turnBased;

  @override
  GameLogic createLogic(
    List<PlayerInfo> players,
    int seed,
    Map<String, dynamic> options,
  ) =>
      LudoLogic(players, seed);
}
