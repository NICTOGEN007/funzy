import 'package:funzy_core/funzy_core.dart';

/// Memory Match. The bot only knows cards it has seen turned over (it can't
/// see face-down cards) and, like a person, forgets some of them. How much it
/// remembers is the difficulty.
class MemoryBot extends BotBrain {
  MemoryBot(super.difficulty, [super.random]);

  /// Chance of remembering a card once it has been seen.
  double get _recall => switch (difficulty) {
        Difficulty.easy => 0.3,
        Difficulty.medium => 0.65,
        Difficulty.hard => 0.95,
      };

  /// Chance of missing a pair it knows about.
  double get _lapse => switch (difficulty) {
        Difficulty.easy => 0.25,
        Difficulty.medium => 0.08,
        Difficulty.hard => 0.0,
      };

  // Memory's state arrives on the host's 20 Hz clock, not after each flip.
  @override
  int get settleMs => 120;

  /// Card index -> symbol, for the cards remembered.
  final Map<int, int> _known = {};
  Set<int> _lastUp = {};

  @override
  void reset() {
    _known.clear();
    _lastUp = {};
  }

  @override
  bool wantsToAct(Map<String, dynamic> state, String me) =>
      state['turn'] == me &&
      state['phase'] == 'play' &&
      state['peeking'] != true;

  /// Learns from every flip it watches, the other player's too.
  @override
  void observe(Map<String, dynamic> state, String me) {
    final cards = [for (final c in state['cards'] as List) c as int];
    final matched = [for (final m in state['matched'] as List) m == true];
    for (var i = 0; i < matched.length; i++) {
      if (matched[i]) _known.remove(i);
    }
    final up = {for (final i in state['up'] as List) i as int};
    for (final i in up) {
      if (!_lastUp.contains(i) && !matched[i] && chance(_recall)) {
        _known[i] = cards[i];
      }
    }
    _lastUp = up;
  }

  @override
  Map<String, dynamic>? decide(Map<String, dynamic> state, String me) {
    observe(state, me);
    final cards = [for (final c in state['cards'] as List) c as int];
    final matched = [for (final m in state['matched'] as List) m == true];
    final up = [for (final i in state['up'] as List) i as int];

    bool available(int i) => !matched[i] && !up.contains(i);
    final unknown = [
      for (var i = 0; i < cards.length; i++)
        if (available(i) && !_known.containsKey(i)) i,
    ];
    final anyFree = [
      for (var i = 0; i < cards.length; i++)
        if (available(i)) i,
    ];
    if (anyFree.isEmpty) return null;

    if (up.length == 1) {
      // Second flip: complete the pair if we remember its partner.
      final face = cards[up.first];
      for (final e in _known.entries) {
        if (e.value == face && e.key != up.first && available(e.key)) {
          if (!chance(_lapse)) return {'card': e.key};
        }
      }
      return {'card': pick(unknown.isNotEmpty ? unknown : anyFree)};
    }

    // First flip: a pair we already know, else somewhere new.
    if (!chance(_lapse)) {
      final bySymbol = <int, List<int>>{};
      for (final e in _known.entries) {
        if (available(e.key)) (bySymbol[e.value] ??= []).add(e.key);
      }
      for (final cardsOfSymbol in bySymbol.values) {
        if (cardsOfSymbol.length >= 2) return {'card': cardsOfSymbol.first};
      }
    }
    return {'card': pick(unknown.isNotEmpty ? unknown : anyFree)};
  }
}
