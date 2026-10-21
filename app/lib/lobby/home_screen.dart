import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../audio/sfx.dart';
import '../net/lan_discovery.dart';
import '../net/relay_config.dart';
import '../ui/bounce.dart';
import '../ui/clay.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'name_store.dart';
import 'online_screen.dart';
import 'room_controller.dart';
import '../settings/settings_screen.dart';
import 'room_screen.dart';
import 'solo_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.nameStore, this.relays});

  /// Where the player's name is remembered; the app's own folder by default.
  final NameStore? nameStore;

  /// The online servers built into the app; the first is the default one a
  /// room code is tried on. The app's own list unless a test gives one.
  final List<Uri>? relays;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final NameStore _names = widget.nameStore ?? FileNameStore();
  final _name = TextEditingController(text: 'Player');
  bool _edited = false;
  bool _applying = false;
  Future<void> _saving = Future.value();
  final _code = TextEditingController();
  final _scanner = LanScanner();
  StreamSubscription<List<DiscoveredRoom>>? _sub;
  List<DiscoveredRoom> _nearby = const [];
  String? _scanError;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _name.addListener(_nameChanged);
    _loadName();
    _startScan();
  }

  /// Puts the remembered name in the box, unless they've already started
  /// typing a different one.
  Future<void> _loadName() async {
    final saved = await _names.load();
    if (!mounted || _edited || saved == null) return;
    _applying = true;
    _name.text = saved;
    _applying = false;
  }

  void _nameChanged() {
    if (_applying) return;
    _edited = true;
    final name = _name.text.trim();
    // One write at a time, in order, so the last thing typed is what is kept.
    _saving = _saving.then((_) => _names.save(name));
  }

  Future<void> _startScan() async {
    try {
      _sub = _scanner.rooms.listen((rooms) => setState(() => _nearby = rooms));
      await _scanner.start();
    } catch (e) {
      if (mounted) setState(() => _scanError = 'Nearby search unavailable');
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _scanner.stop();
    _name.removeListener(_nameChanged);
    _name.dispose();
    _code.dispose();
    super.dispose();
  }

  String get _playerName =>
      _name.text.trim().isEmpty ? 'Player' : _name.text.trim();

  Future<void> _run(
    Future<RoomController> Function() open, {
    bool online = false,
  }) async {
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              online
                  ? onlineErrorMessage(e)
                  : "Couldn't reach that room. Check you're on the same "
                        "Wi-Fi and the host's firewall allows port "
                        '$lanPreferredPort.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The server a code is tried on when no room on this Wi-Fi has it.
  Uri? get _defaultServer {
    final relays = widget.relays ?? builtInRelays;
    return relays.isEmpty ? null : relays.first;
  }

  /// A code opens a room on this Wi-Fi if there is one, otherwise a private
  /// room on the default online server.
  void _joinByCode() {
    final code = _code.text.trim().toUpperCase();
    void say(String text) =>
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(text)));
    if (code.length != 6) {
      say('Enter the 6-character room code');
      return;
    }

    final nearby = _nearby.where((r) => r.code == code);
    if (nearby.isNotEmpty) {
      _run(() => RoomController.join(name: _playerName, room: nearby.first));
      return;
    }
    final server = _defaultServer;
    if (server == null) {
      say('No nearby room with that code');
      return;
    }
    _run(
      () => RoomController.joinOnline(
        name: _playerName,
        server: server,
        code: code,
      ),
      online: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    return FunzyScaffold(
      actions: [
        IconButton(
          key: const Key('openSettings'),
          tooltip: 'Settings',
          icon: const Icon(Icons.settings_rounded),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
          ),
        ),
      ],
      body: AbsorbPointer(
        absorbing: _busy,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
          children: [
            const _Logo(),
            const SizedBox(height: 28),
            FunzyCard(
              child: Row(
                children: [
                  ValueListenableBuilder(
                    valueListenable: _name,
                    builder: (context, value, _) => PlayerAvatar(
                      name: value.text,
                      color: FunzyColors.player(0),
                      size: 48,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: TextField(
                      controller: _name,
                      inputFormatters: [LengthLimitingTextInputFormatter(16)],
                      textCapitalization: TextCapitalization.words,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                      decoration: clayFieldDecoration(labelText: 'Your name'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Bounce(
              sound: Sfx.select,
              child: FilledButton.icon(
                onPressed: () =>
                    _run(() => RoomController.hosting(name: _playerName)),
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.add_rounded),
                label: const Text('Create room'),
              ),
            ),
            const SectionLabel('Join with a code'),
            Row(
              children: [
                Expanded(
                  child: ClayWell(
                    height: 58,
                    child: TextField(
                      controller: _code,
                      inputFormatters: [LengthLimitingTextInputFormatter(6)],
                      textCapitalization: TextCapitalization.characters,
                      textAlign: TextAlign.center,
                      onSubmitted: (_) => _joinByCode(),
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
                      onPressed: _joinByCode,
                      child: const Text('Join'),
                    ),
                  ),
                ),
              ],
            ),
            if (_defaultServer != null)
              const Padding(
                padding: EdgeInsets.fromLTRB(8, 8, 8, 0),
                child: Text(
                  'Finds rooms on this Wi-Fi, or online on the default server',
                  style: TextStyle(color: FunzyColors.textMuted, fontSize: 13),
                ),
              ),
            const SectionLabel('Play online with friends'),
            Bounce(
              sound: Sfx.select,
              child: FilledButton.icon(
                key: const Key('playOnline'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => OnlineScreen(playerName: _playerName),
                  ),
                ),
                icon: const Icon(Icons.public_rounded),
                label: const Text('Play online'),
              ),
            ),
            const SectionLabel('Play on your own'),
            Bounce(
              sound: Sfx.select,
              child: FilledButton.icon(
                key: const Key('playSolo'),
                style: FilledButton.styleFrom(
                  backgroundColor: FunzyColors.mint,
                ),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => SoloScreen(playerName: _playerName),
                  ),
                ),
                icon: const Icon(Icons.smart_toy_rounded),
                label: const Text('Play vs AI'),
              ),
            ),
            SectionLabel(
              'Nearby rooms',
              trailing: _scanError == null
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : null,
            ),
            if (_scanError != null)
              _Hint(icon: Icons.wifi_off_rounded, text: _scanError!)
            else if (_nearby.isEmpty)
              const _Hint(
                icon: Icons.wifi_find_rounded,
                text: 'Looking for rooms on this Wi-Fi...',
              ),
            for (final room in _nearby)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: FunzyCard(
                  onTap: () => _run(
                    () => RoomController.join(name: _playerName, room: room),
                  ),
                  child: Row(
                    children: [
                      PlayerAvatar(
                        name: room.hostName,
                        color: FunzyColors.player(2),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "${room.hostName}'s room",
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              room.code,
                              style: const TextStyle(
                                color: FunzyColors.textMuted,
                                letterSpacing: 2,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const Clay(
          color: FunzyColors.primary,
          radius: 32,
          depth: 11,
          width: 92,
          height: 92,
          child: Icon(
            Icons.sports_esports_rounded,
            size: 50,
            color: FunzyColors.onAccent,
          ),
        ),
        const SizedBox(height: 20),
        Text('Funzy', style: funzyDisplay(size: 56, letterSpacing: 1)),
        const SizedBox(height: 2),
        const Text(
          'Mini-games with friends, on Wi-Fi or online',
          style: TextStyle(color: FunzyColors.textMuted, fontSize: 15),
        ),
      ],
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return FunzyCard(
      color: FunzyColors.surfaceHigh.withValues(alpha: 0.55),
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
    );
  }
}
