import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:funzy_core/funzy_core.dart';

const defaultServerName = 'Funzy Server';

/// A server name as shown to players: one line, trimmed, at most 32 chars.
String cleanServerName(String raw) {
  final name = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (name.isEmpty) return defaultServerName;
  return name.length <= 32 ? name : name.substring(0, 32).trimRight();
}

/// Caps that keep one device from hogging, or probing, a public relay.
class RelayLimits {
  const RelayLimits({
    this.maxRooms = 2000,
    this.maxRoomsPerIp = 3,
    this.maxConnectionsPerIp = 30,
    this.maxGuestsPerRoom = 12,
    this.maxGuestFrameBytes = 64 * 1024,
    this.maxHostFrameBytes = 256 * 1024,
    this.guestFramesPerSecond = 250,
    this.failedLookupsPerMinute = 10,
    this.handshakeTimeout = const Duration(seconds: 10),
    this.pingInterval = const Duration(seconds: 20),
  });

  final int maxRooms;
  final int maxRoomsPerIp;
  final int maxConnectionsPerIp;

  /// Looser than a room's real cap (the host's `RoomHost` enforces that) so a
  /// guest rejoining over a half-dead socket isn't turned away.
  final int maxGuestsPerRoom;
  final int maxGuestFrameBytes;
  final int maxHostFrameBytes;
  final int guestFramesPerSecond;

  /// Unknown or taken codes per address per minute; stops code guessing.
  final int failedLookupsPerMinute;

  /// A guest must send its first frame (`hello`) within this long.
  final Duration handshakeTimeout;

  /// Keeps idle sockets alive through load balancers and spots dead ones.
  final Duration pingInterval;
}

class _Guest {
  _Guest(this.id, this.socket, this.ip);
  final String id;
  final WebSocket socket;
  final String ip;
  Timer? handshake;
  var windowStart = DateTime.now();
  var frames = 0;
}

class _Room {
  _Room(this.code, this.host, this.ip);
  final String code;
  final WebSocket host;
  final String ip;
  final guests = <String, _Guest>{};
  var nextGuest = 0;
}

/// Forwards frames between a room's host and its guests (see
/// `funzy_core/lib/transport/relay.dart` for the protocol). It holds no game
/// state and never parses what guests send, so new games need no change here.
/// Never logs room codes or frame contents.
class RelayServer {
  RelayServer({
    this.limits = const RelayLimits(),
    this.trustProxy = false,
    String name = defaultServerName,
  }) : name = cleanServerName(name);

  /// What players see in the app's server list. Set it per machine.
  final String name;

  final RelayLimits limits;

  /// Behind a reverse proxy the real client is in `X-Forwarded-For`. Only
  /// turn this on when the proxy overwrites that header.
  final bool trustProxy;

  static final _codePattern = RegExp(r'^[A-Z0-9]{4,12}$');

  HttpServer? _server;
  Timer? _sweep;
  final _rooms = <String, _Room>{};
  final _connections = <String, int>{};
  final _roomsByIp = <String, int>{};
  final _failures = <String, List<DateTime>>{};

  int get port => _server!.port;
  int get roomCount => _rooms.length;

  Future<void> start({InternetAddress? address, int port = 0}) async {
    final server = address != null
        ? await HttpServer.bind(address, port)
        : await _bindAny(port);
    _server = server;
    server.listen(_handle);
    _sweep = Timer.periodic(const Duration(minutes: 1), (_) {
      final cutoff = DateTime.now().subtract(const Duration(minutes: 1));
      _failures
          .removeWhere((_, times) => times.every((t) => t.isBefore(cutoff)));
    });
  }

  Future<HttpServer> _bindAny(int port) async {
    try {
      return await HttpServer.bind(InternetAddress.anyIPv6, port,
          v6Only: false);
    } on SocketException {
      return HttpServer.bind(InternetAddress.anyIPv4, port);
    }
  }

  Future<void> close() async {
    _sweep?.cancel();
    await _server?.close(force: true);
    for (final room in _rooms.values.toList()) {
      _closeRoom(room, RelayClose.hostLeft);
    }
  }

  String _ipOf(HttpRequest request) {
    if (trustProxy) {
      final forwarded = request.headers.value('x-forwarded-for');
      if (forwarded != null && forwarded.isNotEmpty) {
        // The last entry is the one our own proxy appended.
        return forwarded.split(',').last.trim();
      }
    }
    return request.connectionInfo?.remoteAddress.address ?? 'unknown';
  }

  Future<void> _handle(HttpRequest request) async {
    final path = request.uri.path;
    if (path == '/health') {
      request.response
        ..statusCode = HttpStatus.ok
        ..write('ok');
      await request.response.close();
      return;
    }
    if (path == '/info') {
      // What the app's server list shows. No room codes, just a count.
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'funzy': 1, 'name': name, 'rooms': _rooms.length}));
      await request.response.close();
      return;
    }
    if (!WebSocketTransformer.isUpgradeRequest(request) ||
        (path != '/host' && path != '/join')) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }
    final ip = _ipOf(request);
    if ((_connections[ip] ?? 0) >= limits.maxConnectionsPerIp) {
      request.response.statusCode = HttpStatus.tooManyRequests;
      await request.response.close();
      return;
    }
    final WebSocket socket;
    try {
      socket = await WebSocketTransformer.upgrade(request);
    } catch (_) {
      return;
    }
    socket.pingInterval = limits.pingInterval;
    _connections.update(ip, (n) => n + 1, ifAbsent: () => 1);
    socket.done.whenComplete(() {
      final left = (_connections[ip] ?? 1) - 1;
      left <= 0 ? _connections.remove(ip) : _connections[ip] = left;
    });

    final code = (request.uri.queryParameters['code'] ?? '').toUpperCase();
    if (path == '/host') {
      _onHost(socket, code, ip);
    } else {
      _onGuest(socket, code, ip);
    }
  }

  bool _limited(String ip) {
    final cutoff = DateTime.now().subtract(const Duration(minutes: 1));
    final times = _failures[ip]?..removeWhere((t) => t.isBefore(cutoff));
    return times != null && times.length >= limits.failedLookupsPerMinute;
  }

  void _fail(String ip) => (_failures[ip] ??= []).add(DateTime.now());

  void _reject(WebSocket socket, int code, [String reason = '']) {
    socket.listen((_) {}); // let the close handshake finish
    socket.close(code, reason);
  }

  void _onHost(WebSocket socket, String code, String ip) {
    if (_limited(ip)) return _reject(socket, RelayClose.rateLimited);
    if (!_codePattern.hasMatch(code) || _rooms.containsKey(code)) {
      _fail(ip);
      return _reject(socket, RelayClose.conflict, 'code unavailable');
    }
    if (_rooms.length >= limits.maxRooms ||
        (_roomsByIp[ip] ?? 0) >= limits.maxRoomsPerIp) {
      return _reject(socket, RelayClose.rateLimited, 'too many rooms');
    }
    final room = _Room(code, socket, ip);
    _rooms[code] = room;
    _roomsByIp.update(ip, (n) => n + 1, ifAbsent: () => 1);
    socket.add(relayOkFrame);
    socket.listen(
      (data) => _fromHost(room, data),
      onDone: () => _closeRoom(room, RelayClose.hostLeft),
      onError: (_) => _closeRoom(room, RelayClose.hostLeft),
      cancelOnError: true,
    );
  }

  void _fromHost(_Room room, Object? data) {
    if (data is! String) return;
    if (data.length > limits.maxHostFrameBytes) {
      return _closeRoom(room, RelayClose.tooBig);
    }
    final Object? json;
    try {
      json = jsonDecode(data);
    } on FormatException {
      return;
    }
    if (json is! Map<String, dynamic>) return;
    final kick = json['kick'];
    if (kick is String) {
      room.guests[kick]?.socket.close(RelayClose.kicked, 'kicked');
      return;
    }
    final to = json['to'], f = json['f'];
    if (to is String && f is String) room.guests[to]?.socket.add(f);
  }

  void _closeRoom(_Room room, int code) {
    if (_rooms[room.code] != room) return;
    _rooms.remove(room.code);
    final left = (_roomsByIp[room.ip] ?? 1) - 1;
    left <= 0 ? _roomsByIp.remove(room.ip) : _roomsByIp[room.ip] = left;
    room.host.close(code == RelayClose.tooBig ? code : 1000);
    for (final guest in room.guests.values.toList()) {
      guest.handshake?.cancel();
      guest.socket.close(RelayClose.hostLeft, 'host left');
    }
    room.guests.clear();
  }

  void _onGuest(WebSocket socket, String code, String ip) {
    if (_limited(ip)) return _reject(socket, RelayClose.rateLimited);
    final room = _rooms[code];
    if (room == null) {
      _fail(ip);
      return _reject(socket, RelayClose.notFound, 'no such room');
    }
    if (room.guests.length >= limits.maxGuestsPerRoom) {
      return _reject(socket, RelayClose.conflict, 'room full');
    }
    final guest = _Guest('r${room.nextGuest++}', socket, ip);
    room.guests[guest.id] = guest;
    socket.add(relayOkFrame);
    room.host.add(jsonEncode({'ev': 'join', 'peer': guest.id}));
    guest.handshake = Timer(limits.handshakeTimeout, () {
      socket.close(RelayClose.handshakeTimeout, 'no hello');
    });
    socket.listen(
      (data) => _fromGuest(room, guest, data),
      onDone: () => _guestGone(room, guest),
      onError: (_) => _guestGone(room, guest),
      cancelOnError: true,
    );
  }

  void _fromGuest(_Room room, _Guest guest, Object? data) {
    if (data is! String) return;
    if (data.length > limits.maxGuestFrameBytes) {
      guest.socket.close(RelayClose.tooBig, 'frame too big');
      return;
    }
    final now = DateTime.now();
    if (now.difference(guest.windowStart) >= const Duration(seconds: 1)) {
      guest.windowStart = now;
      guest.frames = 0;
    }
    if (++guest.frames > limits.guestFramesPerSecond) {
      guest.socket.close(RelayClose.rateLimited, 'too fast');
      return;
    }
    guest.handshake?.cancel();
    guest.handshake = null;
    room.host.add(jsonEncode({'ev': 'msg', 'peer': guest.id, 'f': data}));
  }

  void _guestGone(_Room room, _Guest guest) {
    guest.handshake?.cancel();
    if (room.guests.remove(guest.id) == null) return;
    // Tell the host unless the whole room is already gone.
    if (_rooms[room.code] == room) {
      room.host.add(jsonEncode({'ev': 'leave', 'peer': guest.id}));
    }
  }
}
