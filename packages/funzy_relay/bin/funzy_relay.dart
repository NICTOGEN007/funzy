import 'dart:async';
import 'dart:io';

import 'package:funzy_relay/relay_server.dart';

const _usage = '''
Funzy relay server for online private rooms.

  --name "My Server"   name players see in the app (or SERVER_NAME)
  --port 8080          port to listen on (or PORT, default 8080)

Set TRUST_PROXY=1 only behind a proxy that sets X-Forwarded-For. Put TLS in
front of it so the app can use wss://.''';

Future<void> main(List<String> args) async {
  String? option(String flag) {
    final i = args.indexOf(flag);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  if (args.contains('--help') || args.contains('-h')) {
    stdout.writeln(_usage);
    return;
  }
  final env = Platform.environment;
  final port = int.tryParse(option('--port') ?? env['PORT'] ?? '') ?? 8080;
  final server = RelayServer(
    name: option('--name') ?? env['SERVER_NAME'] ?? defaultServerName,
    trustProxy: env['TRUST_PROXY'] == '1',
  );
  await server.start(port: port);
  stdout.writeln('"${server.name}" listening on port ${server.port}');

  Future<void> stop(ProcessSignal _) async {
    await server.close();
    exit(0);
  }

  ProcessSignal.sigint.watch().listen(stop);
  if (!Platform.isWindows) ProcessSignal.sigterm.watch().listen(stop);
}
