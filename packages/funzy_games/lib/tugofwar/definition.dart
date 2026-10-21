import 'package:funzy_core/funzy_core.dart';

import 'logic.dart';

class TugOfWarGame extends GameDefinition {
  const TugOfWarGame();

  @override
  String get id => 'tugofwar';
  @override
  String get name => 'Tug of War';
  @override
  int get minPlayers => 2;
  @override
  int get maxPlayers => 8;
  @override
  SyncMode get syncMode => SyncMode.realtime;
  @override
  int get tickHz => 20;

  /// Freeze the rope while someone reconnects so nobody loses to a dropped
  /// Wi-Fi.
  @override
  bool get pauseWhenDisconnected => true;

  @override
  GameLogic createLogic(
    List<PlayerInfo> players,
    int seed,
    Map<String, dynamic> options,
  ) =>
      TugOfWarLogic(players, seed);
}
