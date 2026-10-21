import 'package:funzy_core/funzy_core.dart';

/// Snakes & Ladders has no decisions: the die is rolled for you. So this bot
/// just rolls, and it has no difficulty.
class SnakesLaddersBot extends BotBrain {
  SnakesLaddersBot(super.difficulty, [super.random]);

  @override
  Map<String, dynamic>? decide(Map<String, dynamic> state, String me) => {
        'roll': true,
      };
}
