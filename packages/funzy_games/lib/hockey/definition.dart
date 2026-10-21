import 'package:funzy_core/funzy_core.dart';

import 'logic.dart';

class GlowHockey extends GameDefinition {
  const GlowHockey();

  @override
  String get id => 'hockey';
  @override
  String get name => 'Glow Hockey';
  @override
  int get minPlayers => 2;
  @override
  int get maxPlayers => 4;
  @override
  SyncMode get syncMode => SyncMode.realtime;
  @override
  int get tickHz => 30;

  // 1v1 or 2v2; three players would leave one side a mallet short.
  @override
  bool acceptsPlayerCount(int count) => count == 2 || count == 4;
  @override
  String get playerCountHint => '2 or 4 players';

  @override
  bool get pauseWhenDisconnected => true;

  @override
  GameLogic createLogic(
    List<PlayerInfo> players,
    int seed,
    Map<String, dynamic> options,
  ) =>
      HockeyLogic(players, seed, options);
}
