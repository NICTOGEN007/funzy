import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:bonsoir/bonsoir.dart';

const _serviceType = '_funzy._tcp';

/// TCP port tried first for hosting, so a firewall rule can be opened once.
const lanPreferredPort = 47321;

class DiscoveredRoom {
  const DiscoveredRoom({
    required this.code,
    required this.hostName,
    required this.uris,
  });

  final String code;
  final String hostName;

  /// Addresses to try, best first.
  final List<Uri> uris;
}

/// This device's usable LAN IPv4 addresses. Announced in the room's TXT
/// record because zeroconf resolution on some platforms (Avahi) returns only
/// an IPv6 address, or a virtual-network one.
Future<List<String>> lanIpv4Addresses() async {
  final interfaces = await NetworkInterface.list(
    type: InternetAddressType.IPv4,
    includeLoopback: false,
    includeLinkLocal: false,
  );
  const virtual = ['docker', 'br-', 'veth', 'virbr', 'vmnet', 'tun', 'tap'];
  return [
    for (final i in interfaces)
      if (!virtual.any(i.name.startsWith))
        for (final a in i.addresses) a.address,
  ];
}

/// Announces a hosted room on the local network.
class LanAdvertiser {
  LanAdvertiser._(this._broadcast);

  final BonsoirBroadcast _broadcast;

  static Future<LanAdvertiser> start({
    required String code,
    required String hostName,
    required int port,
  }) async {
    final ips = await lanIpv4Addresses();
    final service = BonsoirService(
      name: 'funzy-$code',
      type: _serviceType,
      port: port,
      attributes: {
        'code': code,
        'host': hostName,
        if (ips.isNotEmpty) 'ips': ips.join(','),
      },
    );
    final broadcast = BonsoirBroadcast(service: service);
    await broadcast.initialize();
    await broadcast.start();
    return LanAdvertiser._(broadcast);
  }

  Future<void> stop() => _broadcast.stop();
}

/// Watches for rooms on the local network.
class LanScanner {
  final _rooms = <String, DiscoveredRoom>{}; // key: service name
  final _controller = StreamController<List<DiscoveredRoom>>.broadcast();
  BonsoirDiscovery? _discovery;
  StreamSubscription<BonsoirDiscoveryEvent>? _sub;

  Stream<List<DiscoveredRoom>> get rooms => _controller.stream;
  List<DiscoveredRoom> get current => _rooms.values.toList();

  Future<void> start() async {
    final discovery = BonsoirDiscovery(type: _serviceType);
    _discovery = discovery;
    await discovery.initialize();
    _sub = discovery.eventStream!.listen((event) {
      switch (event) {
        case BonsoirDiscoveryServiceFoundEvent():
          event.service.resolve(discovery.serviceResolver);
        case BonsoirDiscoveryServiceResolvedEvent():
          final s = event.service;
          final code = s.attributes['code'];
          final hosts = candidateHosts(s.attributes['ips'], s.hostAddresses);
          if (code == null || hosts.isEmpty) return;
          _rooms[s.name] = DiscoveredRoom(
            code: code,
            hostName: s.attributes['host'] ?? 'Host',
            uris: [
              for (final h in hosts) Uri(scheme: 'ws', host: h, port: s.port),
            ],
          );
          _controller.add(current);
        case BonsoirDiscoveryServiceLostEvent():
          if (_rooms.remove(event.service.name) != null) {
            _controller.add(current);
          }
        default:
          break;
      }
    });
    await discovery.start();
  }

  Future<void> stop() async {
    await _sub?.cancel();
    await _discovery?.stop();
    await _controller.close();
  }

  /// Announced IPv4 addresses first, then whatever zeroconf resolved
  /// (IPv4 before IPv6), without duplicates.
  @visibleForTesting
  static List<String> candidateHosts(String? announced, List<String> resolved) {
    final announcedIps = (announced ?? '')
        .split(',')
        .where((a) => a.isNotEmpty);
    final rest = [
      ...resolved.where((a) => !a.contains(':')),
      ...resolved.where((a) => a.contains(':')),
    ];
    return {...announcedIps, ...rest}.toList();
  }
}
