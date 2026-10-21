import 'package:funzy_core/funzy_core.dart';

import 'logic.dart';

class Fighters extends GameDefinition {
  const Fighters();

  @override
  String get id => 'fighters';
  @override
  String get name => 'Funzy Fighters';
  @override
  int get minPlayers => 2;
  @override
  int get maxPlayers => 2;
  @override
  SyncMode get syncMode => SyncMode.realtime;
  @override
  int get tickHz => 30;
  @override
  bool get pauseWhenDisconnected => true;

  @override
  GameLogic createLogic(
    List<PlayerInfo> players,
    int seed,
    Map<String, dynamic> options,
  ) =>
      FighterLogic(players, seed, options);
}
