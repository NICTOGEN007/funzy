/// Geometry of the classic 15x15 Ludo board, shared by the rules and the
/// painter. Cells are `(column, row)` with (0, 0) top-left.
///
/// The ring has 52 cells, clockwise. Seat `s` enters at ring cell `s * 13`.
/// A token's progress `rel` runs from 0 (its entry cell) to 56 (home):
/// 0..50 on the ring, 51..55 up its own home column, 56 is the centre.
abstract final class LudoBoard {
  static const ringLength = 52;
  static const seatSpacing = 13;
  static const homeColumnStart = 51;
  static const home = 56;
  static const tokensEach = 4;

  /// The 52 ring cells, clockwise from seat 0's entry cell.
  static const ring = <(int, int)>[
    // along the left arm's top row, towards the centre
    (1, 6), (2, 6), (3, 6), (4, 6), (5, 6),
    // up the top arm's left column
    (6, 5), (6, 4), (6, 3), (6, 2), (6, 1), (6, 0),
    // across the top
    (7, 0), (8, 0),
    // down the top arm's right column (seat 1 enters at (8, 1))
    (8, 1), (8, 2), (8, 3), (8, 4), (8, 5),
    // along the right arm's top row
    (9, 6), (10, 6), (11, 6), (12, 6), (13, 6), (14, 6),
    // down the right edge
    (14, 7), (14, 8),
    // back along the right arm's bottom row (seat 2 enters at (13, 8))
    (13, 8), (12, 8), (11, 8), (10, 8), (9, 8),
    // down the bottom arm's right column
    (8, 9), (8, 10), (8, 11), (8, 12), (8, 13), (8, 14),
    // across the bottom
    (7, 14), (6, 14),
    // up the bottom arm's left column (seat 3 enters at (6, 13))
    (6, 13), (6, 12), (6, 11), (6, 10), (6, 9),
    // along the left arm's bottom row
    (5, 8), (4, 8), (3, 8), (2, 8), (1, 8), (0, 8),
    // up the left edge
    (0, 7), (0, 6),
  ];

  /// The five home-column cells of each seat, nearest the ring first.
  static const homeColumns = <List<(int, int)>>[
    [(1, 7), (2, 7), (3, 7), (4, 7), (5, 7)],
    [(7, 1), (7, 2), (7, 3), (7, 4), (7, 5)],
    [(13, 7), (12, 7), (11, 7), (10, 7), (9, 7)],
    [(7, 13), (7, 12), (7, 11), (7, 10), (7, 9)],
  ];

  /// Where each seat's four tokens wait in their yard.
  static const yards = <List<(int, int)>>[
    [(2, 2), (4, 2), (2, 4), (4, 4)],
    [(10, 2), (12, 2), (10, 4), (12, 4)],
    [(10, 10), (12, 10), (10, 12), (12, 12)],
    [(2, 10), (4, 10), (2, 12), (4, 12)],
  ];

  /// The seats used for [players] players (2 sit opposite each other).
  static List<int> seatsFor(int players) =>
      players == 2 ? const [0, 2] : [for (var i = 0; i < players; i++) i];

  /// Ring index of a token at [rel] (0..50) for [seat].
  static int ringIndex(int seat, int rel) =>
      (seat * seatSpacing + rel) % ringLength;

  /// Entry cells and the star cell eight steps on are safe from capture.
  static bool isSafe(int ringIndex) =>
      ringIndex % seatSpacing == 0 || ringIndex % seatSpacing == 8;

  /// Where a token is drawn: yard (rel -1), ring, home column, or the centre.
  static (double, double) cellOf(int seat, int token, int rel) {
    if (rel < 0) {
      // The yard cells sit on the grid; the pad they stand in is 4x4 cells
      // starting one cell in, so shift half a cell to centre them in it.
      final (x, y) = yards[seat][token];
      return (x - 0.5, y - 0.5);
    }
    if (rel < homeColumnStart) {
      final (x, y) = ring[ringIndex(seat, rel)];
      return (x.toDouble(), y.toDouble());
    }
    if (rel < home) {
      final (x, y) = homeColumns[seat][rel - homeColumnStart];
      return (x.toDouble(), y.toDouble());
    }
    // Home: the middle of the seat's own triangle in the centre square.
    const spots = [(6.0, 7.0), (7.0, 6.0), (8.0, 7.0), (7.0, 8.0)];
    return spots[seat];
  }
}
