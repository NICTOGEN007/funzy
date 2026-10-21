import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:funzy_core/funzy_core.dart';
import 'package:path_provider/path_provider.dart';

/// Servers built into this app, set at build time with
/// `--dart-define=FUNZY_RELAYS=wss://a.example.com,wss://b.example.com`
/// (`FUNZY_RELAY` with a single address also works). Players can add more.
const _configuredRelays = String.fromEnvironment('FUNZY_RELAYS');
const _configuredRelay = String.fromEnvironment('FUNZY_RELAY');

List<Uri> get builtInRelays => [
  for (final raw in '$_configuredRelays,$_configuredRelay'.split(','))
    ?parseRelayUri(raw),
];

/// Accepts `wss://` addresses, and plain `ws://` only for local testing
/// (localhost or a private network) so real traffic is never unencrypted.
Uri? parseRelayUri(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  final uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme == 'wss') return uri;
  if (uri.scheme == 'ws' && _isLocalHost(uri.host)) return uri;
  return null;
}

/// What a player typed into "Add server". A bare address gets `wss://`, or
/// `ws://` on a local network where there is no certificate.
Uri? normalizeRelayAddress(String raw) {
  var text = raw.trim();
  if (text.isEmpty) return null;
  if (!text.contains('://')) {
    final host = Uri.tryParse('//$text')?.host ?? '';
    text = '${_isLocalHost(host) ? 'ws' : 'wss'}://$text';
  }
  final uri = parseRelayUri(text);
  if (uri == null) return null;
  return Uri(
    scheme: uri.scheme,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
  );
}

bool _isLocalHost(String host) {
  if (host == 'localhost' || host.endsWith('.local')) return true;
  final parts = host.split('.').map(int.tryParse).toList();
  if (parts.length != 4 || parts.any((p) => p == null)) return false;
  final [a, b, ...] = parts.cast<int>();
  return a == 127 ||
      a == 10 ||
      (a == 192 && b == 168) ||
      (a == 172 && b >= 16 && b <= 31);
}

/// A relay server that answered, as shown in the server list.
class RelayServerInfo {
  const RelayServerInfo({
    required this.uri,
    required this.name,
    required this.rooms,
    required this.latency,
  });

  final Uri uri;
  final String name;
  final int rooms;
  final Duration latency;
}

typedef RelayProbe = Future<RelayServerInfo?> Function(Uri relay);

/// Asks a relay who it is (`GET /info`). Null if it doesn't answer like a
/// Funzy relay within [timeout].
Future<RelayServerInfo?> probeRelay(
  Uri relay, {
  Duration timeout = const Duration(seconds: 4),
}) async {
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final watch = Stopwatch()..start();
    final url = Uri(
      scheme: relay.scheme == 'wss' ? 'https' : 'http',
      host: relay.host,
      port: relay.hasPort ? relay.port : null,
      path: '/info',
    );
    final response = await (await client.getUrl(url)).close().timeout(timeout);
    if (response.statusCode != HttpStatus.ok) return null;
    final body = await response.transform(utf8.decoder).join().timeout(timeout);
    watch.stop();
    final json = jsonDecode(body);
    if (json is! Map<String, dynamic> || json['funzy'] != 1) return null;
    final name = json['name'], rooms = json['rooms'];
    if (name is! String || rooms is! int) return null;
    return RelayServerInfo(
      uri: relay,
      name: name,
      rooms: rooms,
      latency: watch.elapsed,
    );
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

/// The servers a player added themselves, kept between launches.
abstract class ServerStore {
  Future<List<Uri>> load();
  Future<void> save(List<Uri> servers);
}

class MemoryServerStore implements ServerStore {
  MemoryServerStore([List<Uri> initial = const []]) : _servers = [...initial];
  List<Uri> _servers;

  @override
  Future<List<Uri>> load() async => [..._servers];

  @override
  Future<void> save(List<Uri> servers) async => _servers = [...servers];
}

class FileServerStore implements ServerStore {
  Future<File> get _file async =>
      File('${(await getApplicationSupportDirectory()).path}/servers.json');

  @override
  Future<List<Uri>> load() async {
    try {
      final list = jsonDecode(await (await _file).readAsString());
      return [
        if (list is List)
          for (final item in list)
            if (item is String) ?parseRelayUri(item),
      ];
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> save(List<Uri> servers) async {
    try {
      await (await _file).writeAsString(
        jsonEncode([for (final s in servers) s.toString()]),
      );
    } catch (_) {
      // Not being able to remember a server shouldn't stop play.
    }
  }
}

/// What to tell the player when joining or hosting online fails.
String onlineErrorMessage(Object error) {
  if (error is RelayException) {
    return switch (error.code) {
      RelayClose.notFound => 'No room with that code. Check it and try again.',
      RelayClose.conflict => 'That room is full.',
      RelayClose.rateLimited => 'Too many tries. Wait a minute and try again.',
      _ => _unreachable,
    };
  }
  return _unreachable;
}

const _unreachable =
    "Couldn't reach the online server. Check your internet connection.";
