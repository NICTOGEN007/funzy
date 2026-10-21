import 'package:funzy_core/funzy_core.dart';

import 'logic.dart';

class DotsBoxes extends GameDefinition {
  const DotsBoxes();

  @override
  String get id => 'dotsboxes';
  @override
  String get name => 'Dots & Boxes';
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
      DotsBoxesLogic(players, seed);
}
