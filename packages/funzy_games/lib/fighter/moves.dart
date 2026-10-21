/// Where an attack lands. Low attacks (sweeps) have to be blocked
/// crouching; everything else is stopped by either kind of block.
enum HitLevel { high, mid, low }

/// One attack's timing and effect. Times are seconds; heights are measured
/// up from the attacker's feet and distances forward from their centre.
class FighterMove {
  const FighterMove(
    this.id, {
    required this.startup,
    required this.active,
    required this.recovery,
    required this.damage,
    required this.reach,
    this.y0 = 0.25,
    this.y1 = 0.55,
    this.level = HitLevel.mid,
    this.hitstun = 0.2,
    this.blockstun = 0.1,
    this.push = 0.08,
    this.chip = 0,
    this.knockdown = false,
    this.air = false,
    this.lunge = 0,
    this.grab = false,
    this.speed = 0,
    this.projY = 0.3,
    this.projHalf = 0.07,
    this.chain = const {},
  });

  final String id;
  final double startup, active, recovery;
  final double damage;
  final double reach;
  final double y0, y1;
  final HitLevel level;
  final double hitstun, blockstun;

  /// How far the defender slides back (table units), hit or blocked.
  final double push;

  /// Damage that gets through a block.
  final double chip;
  final bool knockdown;

  /// Thrown from the air; ends when the fighter lands.
  final bool air;

  /// Forward speed while the attack is starting and active.
  final double lunge;

  /// A projectile special when above zero: how fast the shot travels
  /// (units/s), how high off the floor it flies and how wide it is beyond
  /// the body it hits.
  final double speed, projY, projHalf;

  /// A throw: beats blocking, needs both fighters on the ground, and does its
  /// work in the logic rather than through the usual hit pipeline.
  final bool grab;

  /// Button -> next move, once this one has connected. This is what makes
  /// a combo: each link has to be pressed after the last one landed.
  final Map<String, String> chain;

  double get total => startup + active + recovery;
  bool get heavy => knockdown || damage >= 9;
}

const fighterMoves = <String, FighterMove>{
  'jab': FighterMove(
    'jab',
    startup: 0.05,
    active: 0.05,
    recovery: 0.12,
    damage: 5,
    reach: 0.46,
    y0: 0.4,
    y1: 0.6,
    hitstun: 0.22,
    blockstun: 0.1,
    chain: {'punch': 'cross', 'kick': 'roundhouse'},
  ),
  'cross': FighterMove(
    'cross',
    startup: 0.06,
    active: 0.05,
    recovery: 0.15,
    damage: 6,
    reach: 0.5,
    y0: 0.4,
    y1: 0.62,
    hitstun: 0.24,
    blockstun: 0.11,
    push: 0.1,
    lunge: 0.6,
    chain: {'punch': 'haymaker', 'kick': 'roundhouse'},
  ),
  'haymaker': FighterMove(
    'haymaker',
    startup: 0.08,
    active: 0.07,
    recovery: 0.28,
    damage: 10,
    reach: 0.54,
    y0: 0.42,
    y1: 0.65,
    knockdown: true,
    push: 0.15,
    lunge: 0.8,
  ),
  'kick': FighterMove(
    'kick',
    startup: 0.09,
    active: 0.07,
    recovery: 0.2,
    damage: 7,
    reach: 0.6,
    y0: 0.1,
    y1: 0.5,
    hitstun: 0.25,
    blockstun: 0.12,
    push: 0.1,
    chain: {'kick': 'roundhouse', 'punch': 'cross'},
  ),
  'roundhouse': FighterMove(
    'roundhouse',
    startup: 0.1,
    active: 0.08,
    recovery: 0.3,
    damage: 10,
    reach: 0.66,
    y0: 0.25,
    y1: 0.7,
    knockdown: true,
    push: 0.16,
    lunge: 0.7,
  ),
  'uppercut': FighterMove(
    'uppercut',
    startup: 0.07,
    active: 0.08,
    recovery: 0.26,
    damage: 9,
    reach: 0.36,
    y0: 0.1,
    y1: 0.95,
    knockdown: true,
    push: 0.1,
  ),
  'sweep': FighterMove(
    'sweep',
    startup: 0.1,
    active: 0.08,
    recovery: 0.3,
    damage: 7,
    reach: 0.66,
    y0: 0,
    y1: 0.14,
    level: HitLevel.low,
    knockdown: true,
    push: 0.12,
  ),
  'airPunch': FighterMove(
    'airPunch',
    startup: 0.04,
    active: 0.3,
    recovery: 0.1,
    damage: 6,
    reach: 0.44,
    y0: -0.05,
    y1: 0.45,
    level: HitLevel.high,
    hitstun: 0.26,
    blockstun: 0.13,
    air: true,
  ),
  'airKick': FighterMove(
    'airKick',
    startup: 0.05,
    active: 0.3,
    recovery: 0.1,
    damage: 7,
    reach: 0.54,
    y0: -0.1,
    y1: 0.35,
    level: HitLevel.high,
    hitstun: 0.28,
    blockstun: 0.14,
    air: true,
  ),
  // Short reach, slow to recover when it misses: the price for beating a block.
  'throw': FighterMove(
    'throw',
    startup: 0.1,
    active: 0.06,
    recovery: 0.36,
    damage: 0,
    reach: 0.26,
    grab: true,
  ),
  // Specials. The projectiles are cast, then do the damage (see the logic).
  'bolt': FighterMove(
    'bolt',
    startup: 0.1,
    active: 0,
    recovery: 0.22,
    damage: 10,
    reach: 0,
    hitstun: 0.28,
    blockstun: 0.14,
    chip: 1.5,
    push: 0.1,
    speed: 3.6,
    projHalf: 0.05,
  ),
  // A low wave along the floor: crouch-block it or jump it.
  'shockwave': FighterMove(
    'shockwave',
    startup: 0.2,
    active: 0,
    recovery: 0.4,
    damage: 11,
    reach: 0,
    level: HitLevel.low,
    knockdown: true,
    blockstun: 0.18,
    chip: 1.5,
    push: 0.12,
    speed: 1.7,
    projY: 0.07,
    projHalf: 0.1,
  ),
  'shadowStrike': FighterMove(
    'shadowStrike',
    startup: 0.12,
    active: 0.1,
    recovery: 0.3,
    damage: 10,
    reach: 0.58,
    y0: 0.2,
    y1: 0.6,
    hitstun: 0.3,
    blockstun: 0.16,
    chip: 1.5,
    push: 0.12,
    lunge: 4.2,
  ),
  'fireball': FighterMove(
    'fireball',
    startup: 0.14,
    active: 0,
    recovery: 0.32,
    damage: 12,
    reach: 0,
    hitstun: 0.3,
    blockstun: 0.16,
    chip: 1.5,
    push: 0.12,
    speed: 2.4,
  ),
};
