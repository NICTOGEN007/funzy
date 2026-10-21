import '../protocol/envelope.dart';

class PeerMessage {
  const PeerMessage(this.peerId, this.envelope);
  final String peerId;
  final Envelope envelope;
}

/// Host side of a connection medium (loopback, LAN WebSocket, WebRTC).
/// A [RoomHost] can serve several of these at once. Peer ids only need to be
/// unique within one transport.
abstract class HostTransport {
  Stream<String> get peerConnected;
  Stream<String> get peerDisconnected;
  Stream<PeerMessage> get messages;

  void send(String peerId, Envelope envelope);

  /// Drop one peer. Must still emit [peerDisconnected] for it.
  void disconnect(String peerId);

  Future<void> close();
}

/// Client side of a connection to a host.
abstract class ClientTransport {
  Future<void> connect();

  /// Completes (done event) when the connection ends.
  Stream<Envelope> get messages;

  void send(Envelope envelope);
  Future<void> close();
}
