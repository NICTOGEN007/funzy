/// How a game keeps clients in sync.
enum SyncMode {
  /// Host broadcasts state after each accepted action.
  turnBased,

  /// Host runs a fixed-rate tick loop and broadcasts snapshots.
  realtime,
}

class PlayerInfo {
  const PlayerInfo({
    required this.id,
    required this.name,
    this.ready = false,
    this.isHost = false,
    this.connected = true,
  });

  final String id;
  final String name;
  final bool ready;
  final bool isHost;

  /// False while the player is inside their reconnect grace period.
  final bool connected;

  PlayerInfo copyWith({bool? ready, bool? connected}) => PlayerInfo(
        id: id,
        name: name,
        ready: ready ?? this.ready,
        isHost: isHost,
        connected: connected ?? this.connected,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'ready': ready,
        'isHost': isHost,
        'connected': connected,
      };

  factory PlayerInfo.fromJson(Map<String, dynamic> json) => PlayerInfo(
        id: json['id'] as String,
        name: json['name'] as String,
        ready: json['ready'] as bool? ?? false,
        isHost: json['isHost'] as bool? ?? false,
        connected: json['connected'] as bool? ?? true,
      );
}

class GameResult {
  const GameResult({this.winners = const [], this.reason});

  /// Player ids. Empty means a draw (or an abandoned game, see [reason]).
  final List<String> winners;
  final String? reason;

  bool get isDraw => winners.isEmpty;

  Map<String, dynamic> toJson() => {'winners': winners, 'reason': reason};

  factory GameResult.fromJson(Map<String, dynamic> json) => GameResult(
        winners: (json['winners'] as List).cast<String>(),
        reason: json['reason'] as String?,
      );
}

/// Thrown from [GameLogic.onAction] to reject an action. The state is left
/// untouched and only the sender is told.
class InvalidActionException implements Exception {
  const InvalidActionException(this.message);
  final String message;

  @override
  String toString() => 'InvalidActionException: $message';
}

/// Host-only, authoritative game rules. Pure Dart so it unit-tests without
/// a device.
abstract class GameLogic {
  /// Validate and apply [action] from [playerId], or throw
  /// [InvalidActionException].
  void onAction(String playerId, Map<String, dynamic> action);

  /// Advance the simulation. Only called for [SyncMode.realtime] games.
  void tick(Duration dt) {}

  /// A player left mid-game.
  void onPlayerLeft(String playerId) {}

  /// JSON-encodable view of the state for one player (allows hidden info).
  Map<String, dynamic> stateFor(String playerId);

  /// Non-null once the game is over.
  GameResult? get result;
}

/// Describes a game to the room layer. The Flutter view lives in the app,
/// keyed by [id] (see `GameModule`), so this package stays Flutter-free.
abstract class GameDefinition {
  const GameDefinition();

  String get id;
  String get name;
  int get minPlayers;
  int get maxPlayers;
  SyncMode get syncMode;

  /// Snapshots per second for [SyncMode.realtime] games.
  int get tickHz => 20;

  /// Whether a room of [count] players can play this game. Override for
  /// games that only work with certain counts (e.g. 2 or 4).
  bool acceptsPlayerCount(int count) =>
      count >= minPlayers && count <= maxPlayers;

  /// Shown to the host when [acceptsPlayerCount] says no.
  String get playerCountHint => minPlayers == maxPlayers
      ? '$minPlayers players'
      : '$minPlayers-$maxPlayers players';

  /// Real-time games can freeze while a player is inside their reconnect
  /// grace period instead of carrying on without them.
  bool get pauseWhenDisconnected => false;

  /// [options] are whatever the host set in the lobby for this game; they
  /// may be empty or stale, so read them defensively.
  GameLogic createLogic(
    List<PlayerInfo> players,
    int seed,
    Map<String, dynamic> options,
  );
}
