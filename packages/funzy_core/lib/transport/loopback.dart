import 'dart:async';

import '../protocol/envelope.dart';
import 'transport.dart';

/// In-memory transport. The host's own UI and the tests talk to a
/// [RoomHost] through this, so the host takes the same code path as a
/// remote player.
class LoopbackHostTransport implements HostTransport {
  final _connected = StreamController<String>.broadcast();
  final _disconnected = StreamController<String>.broadcast();
  final _messages = StreamController<PeerMessage>.broadcast();
  final _clients = <String, LoopbackClientTransport>{};
  int _nextId = 0;

  @override
  Stream<String> get peerConnected => _connected.stream;
  @override
  Stream<String> get peerDisconnected => _disconnected.stream;
  @override
  Stream<PeerMessage> get messages => _messages.stream;

  /// A new client wired to this host. It joins when [ClientTransport.connect]
  /// is called.
  LoopbackClientTransport createClient() =>
      LoopbackClientTransport._(this, 'lo${_nextId++}');

  void _attach(LoopbackClientTransport client) {
    _clients[client._id] = client;
    _connected.add(client._id);
  }

  void _fromClient(String id, Envelope e) {
    if (_clients.containsKey(id)) _messages.add(PeerMessage(id, e));
  }

  void _clientClosed(String id) {
    if (_clients.remove(id) != null) _disconnected.add(id);
  }

  @override
  void send(String peerId, Envelope envelope) =>
      _clients[peerId]?._toClient.add(envelope);

  @override
  void disconnect(String peerId) {
    final client = _clients.remove(peerId);
    if (client == null) return;
    client._toClient.close();
    _disconnected.add(peerId);
  }

  @override
  Future<void> close() async {
    for (final id in _clients.keys.toList()) {
      disconnect(id);
    }
    await _connected.close();
    await _disconnected.close();
    await _messages.close();
  }
}

class LoopbackClientTransport implements ClientTransport {
  LoopbackClientTransport._(this._host, this._id);

  final LoopbackHostTransport _host;
  final String _id;
  final _toClient = StreamController<Envelope>();

  @override
  Stream<Envelope> get messages => _toClient.stream;

  @override
  Future<void> connect() async => _host._attach(this);

  @override
  void send(Envelope envelope) => _host._fromClient(_id, envelope);

  @override
  Future<void> close() async {
    _host._clientClosed(_id);
    if (!_toClient.isClosed) await _toClient.close();
  }
}
