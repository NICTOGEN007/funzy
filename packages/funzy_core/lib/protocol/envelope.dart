import 'dart:convert';

/// Message types on the wire. Lobby, in-game and control messages share one
/// envelope so transports never need to know what a message means.
abstract final class Msg {
  // client -> host
  static const hello = 'hello';
  static const ready = 'ready';
  static const pickGame = 'pickGame';
  static const start = 'start';
  static const setOptions = 'setOptions';
  static const action = 'action';
  static const toLobby = 'toLobby';
  static const rematch = 'rematch';

  // host -> client
  static const welcome = 'welcome';
  static const lobby = 'lobby';
  static const gameStart = 'gameStart';
  static const state = 'state';
  static const snapshot = 'snapshot';
  static const result = 'result';
  static const error = 'error';

  // both directions
  static const ping = 'ping';
  static const bye = 'bye';
}

/// `{t: type, s: seq, d: payload}`. `seq` is per-sender and lets real-time
/// games drop stale inputs or snapshots.
class Envelope {
  const Envelope(this.type, {this.seq = 0, this.data = const {}});

  final String type;
  final int seq;
  final Map<String, dynamic> data;

  String encode() => jsonEncode({'t': type, 's': seq, 'd': data});

  /// Throws [FormatException] on anything that is not a well-formed envelope.
  static Envelope decode(String raw) {
    final Object? json = jsonDecode(raw);
    if (json is! Map<String, dynamic>) {
      throw const FormatException('envelope is not an object');
    }
    final t = json['t'];
    final s = json['s'];
    final d = json['d'];
    if (t is! String || s is! int || d is! Map<String, dynamic>) {
      throw const FormatException('malformed envelope');
    }
    return Envelope(t, seq: s, data: d);
  }

  @override
  String toString() => 'Envelope($type #$seq $data)';
}
