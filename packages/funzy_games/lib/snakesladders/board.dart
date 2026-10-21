/// The classic 10x10 board. Squares are numbered 1..100 boustrophedon style
/// (left to right on the bottom row, then right to left, and so on).
const boardSize = 100;

/// Ladder bottoms -> tops.
const ladders = <int, int>{
  1: 38,
  4: 14,
  9: 31,
  21: 42,
  28: 84,
  36: 44,
  51: 67,
  71: 91,
  80: 100,
};

/// Snake heads -> tails.
const snakes = <int, int>{
  16: 6,
  47: 26,
  49: 11,
  56: 53,
  62: 19,
  64: 60,
  87: 24,
  93: 73,
  95: 75,
  98: 78,
};

/// Where a piece ends up after landing on [square] (itself if plain).
int resolveSquare(int square) => ladders[square] ?? snakes[square] ?? square;

/// Grid cell of [square] (1..100) as (column, row), row 0 = bottom.
(int, int) squareToCell(int square) {
  final index = square - 1;
  final row = index ~/ 10;
  final col = row.isEven ? index % 10 : 9 - index % 10;
  return (col, row);
}
