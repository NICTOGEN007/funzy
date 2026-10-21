import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../audio/sfx.dart';
import '../net/lan_discovery.dart';
import '../ui/bounce.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'online_screen.dart';
import 'room_controller.dart';
import 'room_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _name = TextEditingController(text: 'Player');
  final _code = TextEditingController();
  final _scanner = LanScanner();
  StreamSubscription<List<DiscoveredRoom>>? _sub;
  List<DiscoveredRoom> _nearby = const [];
  String? _scanError;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _startScan();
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
    _name.dispose();
    _code.dispose();
    super.dispose();
  }

  String get _playerName =>
      _name.text.trim().isEmpty ? 'Player' : _name.text.trim();

  Future<void> _run(Future<RoomController> Function() open) async {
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
              "Couldn't reach that room. Check you're on the same "
              "Wi-Fi and the host's firewall allows port $lanPreferredPort.",
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _joinByCode() {
    final code = _code.text.trim().toUpperCase();
    final match = _nearby.where((r) => r.code == code);
    if (match.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No nearby room with that code')),
      );
      return;
    }
    _run(() => RoomController.join(name: _playerName, room: match.first));
  }

  @override
  Widget build(BuildContext context) {
    return FunzyScaffold(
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
                      decoration: const InputDecoration(
                        labelText: 'Your name',
                        fillColor: Colors.transparent,
                      ),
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
                    decoration: const InputDecoration(hintText: 'ABC123'),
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
        Container(
          width: 76,
          height: 76,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            color: FunzyColors.primary,
          ),
          child: const Icon(
            Icons.sports_esports_rounded,
            size: 40,
            color: FunzyColors.onAccent,
          ),
        ),
        const SizedBox(height: 14),
        Text('Funzy', style: funzyDisplay(size: 52, letterSpacing: 1)),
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
      color: FunzyColors.surface.withValues(alpha: 0.6),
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
