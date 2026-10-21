/// A chess move. Squares are `row * 8 + col`, row 0 being rank 8 (black's
/// back rank) and col 0 the a-file.
class ChessMove {
  const ChessMove(this.from, this.to, {this.promo, this.capture = false});

  final int from;
  final int to;

  /// `q`, `r`, `b` or `n` for a pawn reaching the last rank.
  final String? promo;
  final bool capture;
}

/// Pieces are `P N B R Q K` for white and lowercase for black; `''` is empty.
bool _isWhite(String p) => p == p.toUpperCase();

/// An immutable chess position with legal move generation. No game state
/// (who is who, clocks, results): see `ChessLogic` for that.
class ChessPosition {
  ChessPosition._(
    this.board,
    this.whiteToMove,
    this.castle,
    this.enPassant,
    this.halfmove,
  );

  factory ChessPosition.start() {
    const back = ['r', 'n', 'b', 'q', 'k', 'b', 'n', 'r'];
    final board = List<String>.filled(64, '');
    for (var c = 0; c < 8; c++) {
      board[c] = back[c];
      board[8 + c] = 'p';
      board[48 + c] = 'P';
      board[56 + c] = back[c].toUpperCase();
    }
    // castle: white king side, white queen side, black king side, black queen
    return ChessPosition._(board, true, [true, true, true, true], -1, 0);
  }

  /// Builds a position for tests: [rows] are the eight ranks from 8 down to 1
  /// as strings of eight characters (`.` for empty).
  factory ChessPosition.parse(
    List<String> rows, {
    bool whiteToMove = true,
    List<bool> castle = const [false, false, false, false],
    int enPassant = -1,
    int halfmove = 0,
  }) {
    assert(rows.length == 8 && rows.every((r) => r.length == 8));
    return ChessPosition._(
      [for (final r in rows) ...r.split('').map((c) => c == '.' ? '' : c)],
      whiteToMove,
      [...castle],
      enPassant,
      halfmove,
    );
  }

  final List<String> board;
  final bool whiteToMove;

  /// White king side, white queen side, black king side, black queen side.
  final List<bool> castle;

  /// The square a pawn may capture onto en passant, or -1.
  final int enPassant;

  /// Plies since a capture or pawn move (the fifty-move rule counts these).
  final int halfmove;

  static const _knight = [
    (-2, -1), (-2, 1), (-1, -2), (-1, 2), (1, -2), (1, 2), (2, -1), (2, 1), //
  ];
  static const _king = [
    (-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1), //
  ];
  static const _rook = [(-1, 0), (1, 0), (0, -1), (0, 1)];
  static const _bishop = [(-1, -1), (-1, 1), (1, -1), (1, 1)];

  static bool _in(int r, int c) => r >= 0 && r < 8 && c >= 0 && c < 8;

  /// A key that is equal for positions that repeat (same pieces, side to
  /// move, castling rights and en passant chance).
  String get key => '${board.map((p) => p.isEmpty ? '.' : p).join()}'
      '${whiteToMove ? 'w' : 'b'}${castle.map((b) => b ? 1 : 0).join()}$enPassant';

  int _kingSquare(bool white) => board.indexOf(white ? 'K' : 'k');

  /// Is [sq] attacked by the given side?
  bool isAttacked(int sq, bool byWhite) {
    final r = sq ~/ 8, c = sq % 8;
    String piece(String p) => byWhite ? p : p.toLowerCase();
    // Pawns attack diagonally forward: a white pawn sits one row below.
    final pr = byWhite ? r + 1 : r - 1;
    for (final dc in const [-1, 1]) {
      if (_in(pr, c + dc) && board[pr * 8 + c + dc] == piece('P')) return true;
    }
    for (final (dr, dc) in _knight) {
      if (_in(r + dr, c + dc) && board[(r + dr) * 8 + c + dc] == piece('N')) {
        return true;
      }
    }
    for (final (dr, dc) in _king) {
      if (_in(r + dr, c + dc) && board[(r + dr) * 8 + c + dc] == piece('K')) {
        return true;
      }
    }
    bool ray(List<(int, int)> dirs, String a, String b) {
      for (final (dr, dc) in dirs) {
        var rr = r + dr, cc = c + dc;
        while (_in(rr, cc)) {
          final p = board[rr * 8 + cc];
          if (p.isNotEmpty) {
            if (p == piece(a) || p == piece(b)) return true;
            break;
          }
          rr += dr;
          cc += dc;
        }
      }
      return false;
    }

    return ray(_rook, 'R', 'Q') || ray(_bishop, 'B', 'Q');
  }

  bool inCheck([bool? white]) {
    final w = white ?? whiteToMove;
    final k = _kingSquare(w);
    return k >= 0 && isAttacked(k, !w);
  }

  List<ChessMove> _pseudoMoves() {
    final white = whiteToMove;
    final moves = <ChessMove>[];
    bool enemy(String p) => p.isNotEmpty && _isWhite(p) != white;

    for (var sq = 0; sq < 64; sq++) {
      final p = board[sq];
      if (p.isEmpty || _isWhite(p) != white) continue;
      final r = sq ~/ 8, c = sq % 8;
      switch (p.toUpperCase()) {
        case 'P':
          final dir = white ? -1 : 1;
          final startRow = white ? 6 : 1;
          final lastRow = white ? 0 : 7;
          void add(int to, bool capture) {
            if (to ~/ 8 == lastRow) {
              for (final promo in const ['q', 'r', 'b', 'n']) {
                moves.add(ChessMove(sq, to, promo: promo, capture: capture));
              }
            } else {
              moves.add(ChessMove(sq, to, capture: capture));
            }
          }

          if (_in(r + dir, c) && board[(r + dir) * 8 + c].isEmpty) {
            add((r + dir) * 8 + c, false);
            if (r == startRow && board[(r + 2 * dir) * 8 + c].isEmpty) {
              moves.add(ChessMove(sq, (r + 2 * dir) * 8 + c));
            }
          }
          for (final dc in const [-1, 1]) {
            if (!_in(r + dir, c + dc)) continue;
            final to = (r + dir) * 8 + c + dc;
            if (enemy(board[to]) || to == enPassant) add(to, true);
          }
        case 'N' || 'K':
          for (final (dr, dc) in p.toUpperCase() == 'N' ? _knight : _king) {
            if (!_in(r + dr, c + dc)) continue;
            final to = (r + dr) * 8 + c + dc;
            if (board[to].isEmpty || enemy(board[to])) {
              moves.add(ChessMove(sq, to, capture: board[to].isNotEmpty));
            }
          }
        default:
          final dirs = switch (p.toUpperCase()) {
            'R' => _rook,
            'B' => _bishop,
            _ => [..._rook, ..._bishop],
          };
          for (final (dr, dc) in dirs) {
            var rr = r + dr, cc = c + dc;
            while (_in(rr, cc)) {
              final to = rr * 8 + cc;
              if (board[to].isEmpty) {
                moves.add(ChessMove(sq, to));
              } else {
                if (enemy(board[to])) {
                  moves.add(ChessMove(sq, to, capture: true));
                }
                break;
              }
              rr += dr;
              cc += dc;
            }
          }
      }
    }

    // Castling: rights, empty squares, and the king never in or through check.
    final home = white ? 60 : 4;
    final king = white ? 'K' : 'k', rook = white ? 'R' : 'r';
    if (board[home] == king && !isAttacked(home, !white)) {
      final base = white ? 0 : 2;
      if (castle[base] &&
          board[home + 3] == rook &&
          board[home + 1].isEmpty &&
          board[home + 2].isEmpty &&
          !isAttacked(home + 1, !white) &&
          !isAttacked(home + 2, !white)) {
        moves.add(ChessMove(home, home + 2));
      }
      if (castle[base + 1] &&
          board[home - 4] == rook &&
          board[home - 1].isEmpty &&
          board[home - 2].isEmpty &&
          board[home - 3].isEmpty &&
          !isAttacked(home - 1, !white) &&
          !isAttacked(home - 2, !white)) {
        moves.add(ChessMove(home, home - 2));
      }
    }
    return moves;
  }

  /// The position after [m], which must be a pseudo-legal move.
  ChessPosition apply(ChessMove m) {
    final b = [...board];
    final piece = b[m.from];
    final white = _isWhite(piece);
    final isPawn = piece.toUpperCase() == 'P';
    var capture = m.capture;
    final castle2 = [...castle];

    b[m.from] = '';
    if (isPawn && m.to == enPassant && board[m.to].isEmpty) {
      b[(m.from ~/ 8) * 8 + m.to % 8] = ''; // the pawn that just passed
      capture = true;
    }
    b[m.to] =
        m.promo != null ? (white ? m.promo!.toUpperCase() : m.promo!) : piece;
    if (piece.toUpperCase() == 'K' && (m.to - m.from).abs() == 2) {
      final kingSide = m.to > m.from;
      b[kingSide ? m.from + 1 : m.from - 1] =
          b[kingSide ? m.from + 3 : m.from - 4];
      b[kingSide ? m.from + 3 : m.from - 4] = '';
    }

    // Castling rights go when a king or rook moves, or a rook is taken.
    if (piece == 'K') {
      castle2[0] = castle2[1] = false;
    } else if (piece == 'k') {
      castle2[2] = castle2[3] = false;
    }
    for (final sq in [m.from, m.to]) {
      switch (sq) {
        case 63:
          castle2[0] = false;
        case 56:
          castle2[1] = false;
        case 7:
          castle2[2] = false;
        case 0:
          castle2[3] = false;
      }
    }

    final ep =
        isPawn && (m.to - m.from).abs() == 16 ? (m.from + m.to) ~/ 2 : -1;
    return ChessPosition._(
      b,
      !whiteToMove,
      castle2,
      ep,
      isPawn || capture ? 0 : halfmove + 1,
    );
  }

  /// All legal moves for the side to move.
  List<ChessMove> legalMoves() => [
        for (final m in _pseudoMoves())
          if (!apply(m).inCheck(whiteToMove)) m,
      ];

  /// Neither side can ever mate: bare kings, or one lone minor piece.
  bool get insufficientMaterial {
    final others = [
      for (final p in board)
        if (p.isNotEmpty && p.toUpperCase() != 'K') p.toUpperCase(),
    ];
    return others.isEmpty ||
        (others.length == 1 && (others.first == 'B' || others.first == 'N'));
  }
}
