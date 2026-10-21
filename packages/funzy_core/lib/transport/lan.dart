import 'dart:async';
import 'dart:io';

import '../protocol/envelope.dart';
import 'transport.dart';

/// Host side of LAN play: a WebSocket server on the phone. Discovery
/// (mDNS `_funzy._tcp`) lives in the app because it needs a platform plugin.
class LanHostTransport implements HostTransport {
  /// [port] is tried first so users can open one fixed port in their firewall.
  /// If it is taken (a second room on the same machine) any free port is used;
  /// read the real one from [port] after [start].
  LanHostTransport({this.port = 0});

  int port;

  HttpServer? _server;
  final _sockets = <String, WebSocket>{};
  int _nextId = 0;
  final _connected = StreamController<String>.broadcast();
  final _disconnected = StreamController<String>.broadcast();
  final _messages = StreamController<PeerMessage>.broadcast();

  @override
  Stream<String> get peerConnected => _connected.stream;
  @override
  Stream<String> get peerDisconnected => _disconnected.stream;
  @override
  Stream<PeerMessage> get messages => _messages.stream;

  Future<void> start() async {
    final server = await _bind();
    _server = server;
    port = server.port;
    server.listen((request) async {
      if (!WebSocketTransformer.isUpgradeRequest(request)) {
        request.response
          ..statusCode = HttpStatus.upgradeRequired
          ..close();
        return;
      }
      final socket = await WebSocketTransformer.upgrade(request);
      // Notice peers that vanished (phone asleep, left Wi-Fi) within seconds.
      socket.pingInterval = const Duration(seconds: 5);
      final id = 'ws${_nextId++}';
      _sockets[id] = socket;
      _connected.add(id);
      socket.listen(
        (data) {
          if (data is! String) return;
          try {
            _messages.add(PeerMessage(id, Envelope.decode(data)));
          } on FormatException {
            // Ignore garbage from a misbehaving peer.
          }
        },
        onDone: () => _dropped(id),
        onError: (_) => _dropped(id),
        cancelOnError: true,
      );
    });
  }

  /// Dual-stack so both IPv4 and IPv6 clients can connect (zeroconf may
  /// announce either), falling back to IPv4-only where IPv6 is unavailable
  /// and to any free port if the preferred one is taken.
  Future<HttpServer> _bind() async {
    Future<HttpServer> bind(int port) async {
      try {
        return await HttpServer.bind(InternetAddress.anyIPv6, port,
            v6Only: false);
      } on SocketException {
        if (port != 0) rethrow;
        return HttpServer.bind(InternetAddress.anyIPv4, port);
      }
    }

    try {
      return await bind(port);
    } on SocketException {
      if (port == 0) rethrow;
      return bind(0);
    }
  }

  void _dropped(String id) {
    if (_sockets.remove(id) != null) _disconnected.add(id);
  }

  @override
  void send(String peerId, Envelope envelope) =>
      _sockets[peerId]?.add(envelope.encode());

  @override
  void disconnect(String peerId) {
    final socket = _sockets.remove(peerId);
    if (socket == null) return;
    socket.close();
    _disconnected.add(peerId);
  }

  @override
  Future<void> close() async {
    await _server?.close(force: true);
    for (final id in _sockets.keys.toList()) {
      disconnect(id);
    }
    await _connected.close();
    await _disconnected.close();
    await _messages.close();
  }
}

class LanClientTransport implements ClientTransport {
  LanClientTransport(this.uri,
      {this.connectTimeout = const Duration(seconds: 5)});

  /// e.g. `ws://192.168.1.20:41234`
  final Uri uri;

  /// Without this a dropped SYN (firewall, wrong address) hangs for minutes.
  final Duration connectTimeout;

  WebSocket? _socket;
  StreamSubscription<dynamic>? _socketSub;
  final _messages = StreamController<Envelope>();

  @override
  Stream<Envelope> get messages => _messages.stream;

  @override
  Future<void> connect() async {
    final socket =
        await WebSocket.connect(uri.toString()).timeout(connectTimeout);
    socket.pingInterval = const Duration(seconds: 5);
    _socket = socket;
    _socketSub = socket.listen(
      (data) {
        if (data is! String || _messages.isClosed) return;
        try {
          _messages.add(Envelope.decode(data));
        } on FormatException {
          // Ignore garbage from the host.
        }
      },
      onDone: _closeMessages,
      onError: (_) => _closeMessages(),
      cancelOnError: true,
    );
  }

  void _closeMessages() {
    if (!_messages.isClosed) _messages.close();
  }

  @override
  void send(Envelope envelope) => _socket?.add(envelope.encode());

  @override
  Future<void> close() async {
    await _socketSub?.cancel();
    await _socket?.close();
    if (!_messages.isClosed) await _messages.close();
  }
}
