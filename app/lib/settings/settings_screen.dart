import 'package:flutter/material.dart';
import 'package:funzy_core/funzy_core.dart' show Difficulty;

import '../audio/sfx.dart';
import '../ui/bounce.dart';
import '../ui/haptics.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'app_settings.dart';

/// Sound, vibration, the bots' default difficulty and the Fighters buttons.
/// Everything applies the moment it is changed and is remembered.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, this.settings});

  /// The app's own settings unless a test gives some.
  final AppSettings? settings;

  @override
  Widget build(BuildContext context) {
    final s = settings ?? AppSettings.instance;
    return FunzyScaffold(
      title: 'Settings',
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_rounded),
        onPressed: () => Navigator.of(context).maybePop(),
      ),
      body: ListenableBuilder(
        listenable: s,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
          children: [
            const SectionLabel('Sound'),
            FunzyCard(
              child: Column(
                children: [
                  _SwitchRow(
                    key: const Key('settings-sound'),
                    icon: Icons.volume_up_rounded,
                    title: 'Sound effects',
                    value: s.soundOn,
                    onChanged: s.setSoundOn,
                  ),
                  const SizedBox(height: 6),
                  _SliderRow(
                    key: const Key('settings-volume'),
                    icon: Icons.volume_down_rounded,
                    title: 'Volume',
                    value: s.volume,
                    enabled: s.soundOn,
                    onChanged: s.setVolume,
                    // Let them hear how loud it now is.
                    onChangeEnd: (_) => SfxService.instance.play(Sfx.select),
                  ),
                ],
              ),
            ),
            const SectionLabel('Touch'),
            FunzyCard(
              child: _SwitchRow(
                key: const Key('settings-vibration'),
                icon: Icons.vibration_rounded,
                title: 'Vibration',
                subtitle: 'Buzzes on taps, hits and goals',
                value: s.vibration,
                onChanged: (on) {
                  s.setVibration(on);
                  if (on) Haptics.medium(); // a sample
                },
              ),
            ),
            const SectionLabel('Play vs AI'),
            FunzyCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Starting difficulty',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'What the bots are set to when you open Play vs AI.',
                    style: TextStyle(color: FunzyColors.textMuted),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final d in Difficulty.values)
                        Bounce(
                          sound: Sfx.select,
                          child: ChoiceChip(
                            key: ValueKey('settings-${d.name}'),
                            label: Text(d.label),
                            selected: s.difficulty == d,
                            showCheckmark: false,
                            labelStyle: const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: FunzyColors.ink,
                            ),
                            onSelected: (_) => s.setDifficulty(d),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SectionLabel('Funzy Fighters'),
            FunzyCard(
              child: _SliderRow(
                key: const Key('settings-opacity'),
                icon: Icons.touch_app_rounded,
                title: 'Button opacity',
                note: 'See-through buttons hide less of the fight',
                value: s.controlOpacity,
                min: 0.3,
                onChanged: s.setControlOpacity,
              ),
            ),
            const SizedBox(height: 24),
            Bounce(
              child: OutlinedButton.icon(
                key: const Key('settings-reset'),
                onPressed: () {
                  s.resetToDefaults();
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      const SnackBar(content: Text('Settings reset')),
                    );
                },
                icon: const Icon(Icons.restart_alt_rounded),
                label: const Text('Reset to defaults'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: FunzyColors.primaryDeep),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: const TextStyle(color: FunzyColors.textMuted),
                ),
            ],
          ),
        ),
        Switch(value: value, onChanged: onChanged),
      ],
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.onChanged,
    this.onChangeEnd,
    this.enabled = true,
    this.min = 0,
    this.note,
  });

  final IconData icon;
  final String title;
  final String? note;
  final double value;
  final double min;
  final bool enabled;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final percent = (value * 100).round();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              icon,
              color: enabled ? FunzyColors.primaryDeep : FunzyColors.textMuted,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
            ),
            Text(
              '$percent%',
              style: funzyDisplay(
                size: 18,
                color: enabled ? FunzyColors.ink : FunzyColors.textMuted,
              ),
            ),
          ],
        ),
        Slider(
          value: value.clamp(min, 1.0),
          min: min,
          onChanged: enabled ? onChanged : null,
          onChangeEnd: enabled ? onChangeEnd : null,
        ),
        if (note != null)
          Text(note!, style: const TextStyle(color: FunzyColors.textMuted)),
      ],
    );
  }
}
