/// A fighter you can pick: the same moves, tuned differently, plus a special
/// of their own. Numbers are multipliers on the base values in the logic;
/// [color] is an ARGB value so this file stays free of Flutter.
class FighterStyle {
  const FighterStyle(
    this.id,
    this.name, {
    required this.blurb,
    required this.color,
    required this.special,
    required this.specialName,
    this.specialCost = 50,
    this.hp = 100,
    this.speed = 1,
    this.jump = 1,
    this.damage = 1,
    this.throwDamage = 12,
  });

  final String id;
  final String name;

  /// One line for the select screen.
  final String blurb;
  final int color;

  /// Id of the move (in `fighterMoves`) the special button performs.
  final String special;
  final String specialName;
  final double specialCost;

  final double hp;

  /// Walking, dashing and jump drift.
  final double speed;
  final double jump;

  /// Multiplies the damage of everything they land except throws.
  final double damage;
  final double throwDamage;
}

const fighterStyles = <FighterStyle>[
  FighterStyle(
    'blaze',
    'Blaze',
    blurb: 'Well rounded. A fireball to keep people honest.',
    color: 0xFFFF3D8B,
    special: 'fireball',
    specialName: 'Fireball',
  ),
  FighterStyle(
    'shade',
    'Shade',
    blurb: 'Fast and slippery, but fragile. Dashes in with a shadow strike.',
    color: 0xFF9D7BFF,
    special: 'shadowStrike',
    specialName: 'Shadow Strike',
    specialCost: 40,
    hp: 90,
    speed: 1.2,
    jump: 1.1,
    damage: 0.95,
    throwDamage: 10,
  ),
  FighterStyle(
    'brute',
    'Brute',
    blurb: 'Slow and tough. Hits hard, throws harder, slams the floor.',
    color: 0xFFFF8A3D,
    special: 'shockwave',
    specialName: 'Shockwave',
    hp: 120,
    speed: 0.82,
    jump: 0.9,
    damage: 1.12,
    throwDamage: 16,
  ),
  FighterStyle(
    'volt',
    'Volt',
    blurb: 'Keeps its distance and zaps. Weaker up close.',
    color: 0xFFFFE14D,
    special: 'bolt',
    specialName: 'Bolt',
    specialCost: 35,
    hp: 95,
    damage: 0.9,
    throwDamage: 10,
  ),
];

int fighterStyleIndex(String id) => fighterStyles.indexWhere((s) => s.id == id);
