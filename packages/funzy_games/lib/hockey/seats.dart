/// Who plays where. Seat order is the whole team layout: with two players
/// it is `[A, B]`; with four it is `[A defender, A attacker, B defender,
/// B attacker]`. The host edits it in the lobby (the `seats` option) and
/// both the lobby and the rules read it through [resolve], so a stale list
/// (someone left, someone joined) can never put the two out of step.
class HockeySeats {
  const HockeySeats(this.ids);

  final List<String> ids;

  bool get doubles => ids.length == 4;

  int teamOf(int seat) => doubles ? seat ~/ 2 : seat;

  /// Defenders guard the back of a doubles half; in 1v1 nobody is.
  bool isDefender(int seat) => doubles && seat.isEven;

  int seatOf(String playerId) => ids.indexOf(playerId);

  /// Seat order for [playerIds] given the host's saved choice, if any.
  /// Unknown or repeated ids in [saved] are ignored and anyone it misses is
  /// seated in join order.
  factory HockeySeats.resolve(List<String> playerIds, Object? saved) {
    final out = <String>[];
    if (saved is List) {
      for (final id in saved) {
        if (id is String && playerIds.contains(id) && !out.contains(id)) {
          out.add(id);
        }
      }
    }
    for (final id in playerIds) {
      if (!out.contains(id)) out.add(id);
    }
    return HockeySeats(out);
  }

  /// The order after swapping the players in seats [a] and [b].
  List<String> swapped(int a, int b) {
    final out = [...ids];
    final tmp = out[a];
    out[a] = out[b];
    out[b] = tmp;
    return out;
  }
}
