import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../protocol/envelope.dart';
import 'transport.dart';

/// Internet play goes through a relay server (`packages/funzy_relay`): the
/// host's phone can't accept inbound connections, so both sides dial out and
/// the relay forwards frames by room code. It never reads envelopes.
///
/// Guests connect to `<relay>/join?code=ABC123` and then exchange plain
/// envelopes. The host connects to `<relay>/host?code=ABC123`, where every
/// frame is wrapped so it can tell guests apart:
///
/// * relay to host: `{ev: 'join'|'leave', peer}` or `{ev: 'msg', peer, f}`
/// * host to relay: `{to: peer, f}` or `{kick: peer}`
///
/// `f` is an encoded envelope, as a string. After a successful connect the
/// relay sends one `{relay: 'ok'}` frame; a refusal is a close with one of the
/// [RelayClose] codes instead.
abstract final class RelayClose {
  static const hostLeft = 4410;
  static const notFound = 4404;
  static const handshakeTimeout = 4408;
  static const conflict = 4409; // code taken, or the room is full
  static const kicked = 4412;
  static const rateLimited = 4429;
  static const tooBig = 1009;
}

const relayOkFrame = '{"relay":"ok"}';

/// The relay refused or dropped the connection; [code] is a [RelayClose].
class RelayException implements Exception {
  const RelayException(this.code, [this.reason = '']);
  final int code;
  final String reason;

  bool get notFound => code == RelayClose.notFound;
  bool get conflict => code == RelayClose.conflict;
  bool get rateLimited => code == RelayClose.rateLimited;

  @override
  String toString() => 'RelayException($code $reason)';
}

Uri _endpoint(Uri relay, String path, String code) => relay.replace(
      path: path,
      queryParameters: {'code': code},
    );

/// Connects and waits for the relay's ok frame; throws [RelayException] if the
/// relay closes the socket first. Later frames go to [onData].
Future<WebSocket> _dial(
  Uri uri,
  Duration timeout,
  void Function(String data) onData,
  void Function() onDone,
) async {
  final socket = await WebSocket.connect(uri.toString()).timeout(timeout);
  socket.pingInterval = const Duration(seconds: 10);
  final ready = Completer<void>();
  socket.listen(
    (data) {
      if (!ready.isCompleted) {
        if (data == relayOkFrame) {
          ready.complete();
        } else {
          ready.completeError(const RelayException(0, 'unexpected reply'));
        }
        return;
      }
      if (data is String) onData(data);
    },
    onDone: () {
      if (!ready.isCompleted) {
        ready.completeError(
          RelayException(socket.closeCode ?? 0, socket.closeReason ?? ''),
        );
      }
      onDone();
    },
    onError: (_) {
      if (!ready.isCompleted) ready.completeError(const RelayException(0));
      onDone();
    },
    cancelOnError: true,
  );
  try {
    await ready.future.timeout(timeout);
  } catch (_) {
    await socket.close();
    rethrow;
  }
  return socket;
}

/// Host side of internet play: one socket to the relay carrying every guest.
class RelayHostTransport implements HostTransport {
  /// [relay] is the server's base address, e.g. `wss://relay.example.com`.
  RelayHostTransport(this.relay, this.code,
      {this.connectTimeout = const Duration(seconds: 8)});

  final Uri relay;
  final String code;
  final Duration connectTimeout;

  WebSocket? _socket;
  final _peers = <String>{};
  final _lost = Completer<void>();
  bool _closing = false;
  final _connected = StreamController<String>.broadcast();
  final _disconnected = StreamController<String>.broadcast();
  final _messages = StreamController<PeerMessage>.broadcast();

  @override
  Stream<String> get peerConnected => _connected.stream;
  @override
  Stream<String> get peerDisconnected => _disconnected.stream;
  @override
  Stream<PeerMessage> get messages => _messages.stream;

  /// Completes if the relay connection ends (not when [close] is called), so
  /// the app can tell the host their room is no longer reachable.
  Future<void> get lost => _lost.future;

  /// Registers the room. Throws [RelayException] if the code is taken or the
  /// relay is busy, or a socket error if it can't be reached.
  Future<void> start() async {
    _socket = await _dial(
      _endpoint(relay, '/host', code),
      connectTimeout,
      _onFrame,
      _onClosed,
    );
  }

  void _onFrame(String data) {
    final Object? json;
    try {
      json = jsonDecode(data);
    } on FormatException {
      return;
    }
    if (json is! Map<String, dynamic>) return;
    final peer = json['peer'];
    if (peer is! String) return;
    switch (json['ev']) {
      case 'join':
        if (_peers.add(peer)) _connected.add(peer);
      case 'leave':
        if (_peers.remove(peer)) _disconnected.add(peer);
      case 'msg':
        final f = json['f'];
        if (f is! String || !_peers.contains(peer)) return;
        try {
          _messages.add(PeerMessage(peer, Envelope.decode(f)));
        } on FormatException {
          // Ignore garbage from a misbehaving guest.
        }
    }
  }

  void _onClosed() {
    for (final peer in _peers.toList()) {
      _peers.remove(peer);
      if (!_disconnected.isClosed) _disconnected.add(peer);
    }
    if (!_closing && !_lost.isCompleted) _lost.complete();
  }

  @override
  void send(String peerId, Envelope envelope) {
    if (!_peers.contains(peerId)) return;
    _socket?.add(jsonEncode({'to': peerId, 'f': envelope.encode()}));
  }

  @override
  void disconnect(String peerId) {
    if (!_peers.remove(peerId)) return;
    _socket?.add(jsonEncode({'kick': peerId}));
    _disconnected.add(peerId);
  }

  @override
  Future<void> close() async {
    _closing = true; // closing the room is deliberate, not "lost"
    await _socket?.close();
    _peers.clear();
    await _connected.close();
    await _disconnected.close();
    await _messages.close();
  }
}

/// Guest side of internet play: a plain connection to the host, via the relay.
class RelayClientTransport implements ClientTransport {
  RelayClientTransport(this.relay, this.code,
      {this.connectTimeout = const Duration(seconds: 8)});

  final Uri relay;
  final String code;
  final Duration connectTimeout;

  WebSocket? _socket;
  final _messages = StreamController<Envelope>();

  @override
  Stream<Envelope> get messages => _messages.stream;

  /// Throws [RelayException] if the room doesn't exist, is full, or the relay
  /// is limiting this device.
  @override
  Future<void> connect() async {
    _socket = await _dial(
      _endpoint(relay, '/join', code),
      connectTimeout,
      (data) {
        if (_messages.isClosed) return;
        try {
          _messages.add(Envelope.decode(data));
        } on FormatException {
          // Ignore garbage from the host.
        }
      },
      () {
        if (!_messages.isClosed) _messages.close();
      },
    );
  }

  @override
  void send(Envelope envelope) => _socket?.add(envelope.encode());

  @override
  Future<void> close() async {
    await _socket?.close();
    if (!_messages.isClosed) await _messages.close();
  }
}
