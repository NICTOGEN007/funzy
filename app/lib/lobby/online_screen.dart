import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../audio/sfx.dart';
import '../net/relay_config.dart';
import '../ui/bounce.dart';
import '../ui/clay.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'room_controller.dart';
import 'room_screen.dart';

/// Online play: pick one of the servers that answer, then create a private
/// room on it or join one with its code. With no server up there is nothing
/// to play on, and the screen says so.
class OnlineScreen extends StatefulWidget {
  const OnlineScreen({
    super.key,
    required this.playerName,
    this.builtIn,
    this.store,
    this.probe,
  });

  final String playerName;

  /// Servers built into the app; defaults to the ones it was built with.
  final List<Uri>? builtIn;

  /// Where servers the player added are kept; defaults to a file.
  final ServerStore? store;
  final RelayProbe? probe;

  @override
  State<OnlineScreen> createState() => _OnlineScreenState();
}

class _OnlineScreenState extends State<OnlineScreen> {
  late final List<Uri> _builtIn = widget.builtIn ?? builtInRelays;
  late final ServerStore _store = widget.store ?? FileServerStore();
  late final RelayProbe _probe = widget.probe ?? probeRelay;
  final _code = TextEditingController();

  List<Uri> _added = [];
  final Map<Uri, RelayServerInfo?> _results = {};
  bool _checking = true;
  bool _busy = false;
  Uri? _selected;

  List<Uri> get _servers => [
    ..._builtIn,
    for (final s in _added)
      if (!_builtIn.contains(s)) s,
  ];

  RelayServerInfo? get _selectedInfo =>
      _selected == null ? null : _results[_selected];

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    _added = await _store.load();
    if (mounted) setState(() {});
    await _refresh();
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() => _checking = true);
    final servers = _servers;
    final found = await Future.wait(servers.map(_probe));
    if (!mounted) return;
    setState(() {
      _results
        ..clear()
        ..addEntries([
          for (final (i, s) in servers.indexed) MapEntry(s, found[i]),
        ]);
      if (_selectedInfo == null) {
        _selected = servers
            .where((s) => _results[s] != null)
            .cast<Uri?>()
            .firstOrNull;
      }
      _checking = false;
    });
  }

  Future<void> _addServer() async {
    final address = await showDialog<String>(
      context: context,
      builder: (_) => const _AddServerDialog(),
    );
    if (address == null || !mounted) return;
    final uri = normalizeRelayAddress(address);
    if (uri == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "That isn't a valid server address. Use a secure address like "
            'relay.example.com.',
          ),
        ),
      );
      return;
    }
    if (_servers.contains(uri)) return;
    setState(() => _added = [..._added, uri]);
    await _store.save(_added);
    await _refresh();
    if (mounted && _results[uri] != null) setState(() => _selected = uri);
  }

  Future<void> _removeServer(Uri uri) async {
    setState(() {
      _added = [..._added]..remove(uri);
      _results.remove(uri);
      if (_selected == uri) _selected = null;
    });
    await _store.save(_added);
    await _refresh();
  }

  Future<void> _open(Future<RoomController> Function() open) async {
    setState(() => _busy = true);
    try {
      final controller = await open();
      if (!mounted) return controller.dispose();
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => RoomScreen(controller: controller),
        ),
      );
      controller.dispose();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(onlineErrorMessage(e))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted) _refresh(); // room counts and who is still up
  }

  void _create(Uri server) => _open(
    () => RoomController.hostingOnline(name: widget.playerName, server: server),
  );

  void _join(Uri server) {
    final code = _code.text.trim().toUpperCase();
    if (code.length != 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter the 6-character room code')),
      );
      return;
    }
    _open(
      () => RoomController.joinOnline(
        name: widget.playerName,
        server: server,
        code: code,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final servers = _servers;
    final anyUp = _results.values.any((r) => r != null);
    final selected = _selectedInfo;
    return FunzyScaffold(
      title: 'Play online',
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_rounded),
        onPressed: () => Navigator.of(context).maybePop(),
      ),
      body: AbsorbPointer(
        absorbing: _busy,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
          children: [
            SectionLabel(
              'Servers',
              trailing: _checking
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : IconButton(
                      key: const Key('refreshServers'),
                      tooltip: 'Check again',
                      visualDensity: VisualDensity.compact,
                      onPressed: _refresh,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
            ),
            if (_checking && _results.isEmpty)
              const _Note(
                icon: Icons.cloud_sync_rounded,
                text: 'Looking for servers...',
              )
            else if (!anyUp)
              const _Note(
                icon: Icons.cloud_off_rounded,
                text:
                    "No servers available. You can't play online until a "
                    'server is running.',
              ),
            for (final server in servers)
              _ServerCard(
                key: Key('server-$server'),
                uri: server,
                info: _results[server],
                checked: _results.containsKey(server),
                selected: server == _selected,
                onTap: _results[server] == null
                    ? null
                    : () => setState(() => _selected = server),
                onRemove: _builtIn.contains(server)
                    ? null
                    : () => _removeServer(server),
              ),
            const SizedBox(height: 4),
            Bounce(
              child: OutlinedButton.icon(
                key: const Key('addServer'),
                onPressed: _addServer,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add a server'),
              ),
            ),
            if (selected != null) ...[
              SectionLabel('Play on ${selected.name}'),
              Bounce(
                sound: Sfx.select,
                child: FilledButton.icon(
                  key: const Key('createOnline'),
                  onPressed: () => _create(selected.uri),
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.public_rounded),
                  label: const Text('Create private room'),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: ClayWell(
                      height: 58,
                      child: TextField(
                        key: const Key('onlineCode'),
                        controller: _code,
                        inputFormatters: [LengthLimitingTextInputFormatter(6)],
                        textCapitalization: TextCapitalization.characters,
                        textAlign: TextAlign.center,
                        onSubmitted: (_) => _join(selected.uri),
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 6,
                        ),
                        decoration: clayFieldDecoration(hintText: 'ABC123'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 110,
                    height: 56,
                    child: Bounce(
                      child: OutlinedButton(
                        key: const Key('onlineJoin'),
                        onPressed: () => _join(selected.uri),
                        child: const Text('Join'),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ServerCard extends StatelessWidget {
  const _ServerCard({
    super.key,
    required this.uri,
    required this.info,
    required this.checked,
    required this.selected,
    required this.onTap,
    required this.onRemove,
  });

  final Uri uri;
  final RelayServerInfo? info;
  final bool checked;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final up = info != null;
    final String detail;
    if (up) {
      final rooms = info!.rooms;
      detail =
          '${uri.host} · $rooms ${rooms == 1 ? 'room' : 'rooms'} · '
          '${info!.latency.inMilliseconds} ms';
    } else {
      detail = checked ? '${uri.host} · Offline' : uri.host;
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: FunzyCard(
        onTap: onTap,
        borderColor: selected ? FunzyColors.primaryDeep : null,
        color: up ? null : FunzyColors.surfaceHigh.withValues(alpha: 0.6),
        child: Row(
          children: [
            Icon(
              up ? Icons.dns_rounded : Icons.cloud_off_rounded,
              color: up ? FunzyColors.primaryDeep : FunzyColors.textMuted,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    up ? info!.name : 'Unavailable server',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: up ? null : FunzyColors.textMuted,
                    ),
                  ),
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: FunzyColors.textMuted),
                  ),
                ],
              ),
            ),
            if (onRemove != null)
              IconButton(
                tooltip: 'Remove server',
                visualDensity: VisualDensity.compact,
                onPressed: onRemove,
                icon: const Icon(Icons.close_rounded),
              )
            else if (selected)
              Icon(Icons.check_circle_rounded, color: FunzyColors.primaryDeep),
          ],
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: FunzyCard(
        color: FunzyColors.surfaceHigh.withValues(alpha: 0.6),
        child: Row(
          children: [
            Icon(icon, color: FunzyColors.textMuted),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                style: const TextStyle(color: FunzyColors.textMuted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddServerDialog extends StatefulWidget {
  const _AddServerDialog();

  @override
  State<_AddServerDialog> createState() => _AddServerDialogState();
}

class _AddServerDialogState extends State<_AddServerDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add a server'),
      content: ClayWell(
        height: 56,
        child: TextField(
          key: const Key('serverAddress'),
          controller: _controller,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: clayFieldDecoration(hintText: 'relay.example.com'),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: const Text('Add'),
        ),
      ],
    );
  }
}
