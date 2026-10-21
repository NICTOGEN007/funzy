import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funzy/audio/sfx.dart';
import 'package:funzy/lobby/home_screen.dart';
import 'package:funzy/lobby/name_store.dart';
import 'package:funzy/settings/app_settings.dart';
import 'package:funzy/settings/settings_screen.dart';
import 'package:funzy/ui/haptics.dart';
import 'package:funzy/ui/theme.dart';
import 'package:funzy_core/funzy_core.dart' show Difficulty;

void main() {
  setUpAll(() => SfxService.instance.enabled = false);

  // Settings reach into the sound engine and the vibration switch, which are
  // shared by the whole app: put them back after each test.
  tearDown(() {
    SfxService.instance.muted.value = false;
    SfxService.instance.masterVolume.value = 1;
    Haptics.enabled = true;
  });

  group('AppSettings', () {
    test('starts with everything on, full volume and Medium bots', () {
      final s = AppSettings(store: MemorySettingsStore());
      addTearDown(s.dispose);
      expect(s.volume, 1);
      expect(s.soundOn, isTrue);
      expect(s.vibration, isTrue);
      expect(s.difficulty, Difficulty.medium);
      expect(s.controlOpacity, AppSettings.defaultControlOpacity);
    });

    test('what was saved comes back and is applied', () async {
      final store = MemorySettingsStore({
        'volume': 0.4,
        'sound': false,
        'vibration': false,
        'difficulty': 'hard',
        'controlOpacity': 0.9,
      });
      final s = AppSettings(store: store);
      addTearDown(s.dispose);
      await s.load();
      expect(s.volume, 0.4);
      expect(s.soundOn, isFalse);
      expect(s.vibration, isFalse);
      expect(s.difficulty, Difficulty.hard);
      expect(s.controlOpacity, 0.9);
      expect(SfxService.instance.masterVolume.value, 0.4);
      expect(SfxService.instance.muted.value, isTrue);
      expect(Haptics.enabled, isFalse);
    });

    test('nonsense in the saved file is ignored', () async {
      final s = AppSettings(
        store: MemorySettingsStore({
          'volume': 7,
          'sound': 'yes',
          'difficulty': 'impossible',
          'controlOpacity': -3,
        }),
      );
      addTearDown(s.dispose);
      await s.load();
      expect(s.volume, 1, reason: 'clamped to the top');
      expect(s.soundOn, isTrue);
      expect(s.difficulty, Difficulty.medium);
      expect(s.controlOpacity, 0.3, reason: 'clamped to the bottom');
    });

    test('every change is saved, in order, and survives a restart', () async {
      final dir = Directory.systemTemp.createTempSync('funzy-settings');
      addTearDown(() => dir.deleteSync(recursive: true));
      FileSettingsStore store() =>
          FileSettingsStore(file: () async => File('${dir.path}/s.json'));

      final first = AppSettings(store: store());
      await first.load();
      first
        ..setVolume(0.25)
        ..setVibration(false)
        ..setDifficulty(Difficulty.easy)
        ..setVolume(0.6);
      await first.saved;
      first.dispose();

      final second = AppSettings(store: store());
      addTearDown(second.dispose);
      await second.load();
      expect(second.volume, 0.6, reason: 'the last write wins');
      expect(second.vibration, isFalse);
      expect(second.difficulty, Difficulty.easy);
    });

    test('a missing or broken file just means the defaults', () async {
      final dir = Directory.systemTemp.createTempSync('funzy-settings');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/s.json')..writeAsStringSync('{ not json');
      final s = AppSettings(store: FileSettingsStore(file: () async => file));
      addTearDown(s.dispose);
      await s.load();
      expect(s.volume, 1);
      final missing = AppSettings(
        store: FileSettingsStore(
          file: () async => File('${dir.path}/nope/none.json'),
        ),
      );
      addTearDown(missing.dispose);
      await missing.load();
      expect(missing.soundOn, isTrue);
    });

    test('changes reach the sound engine and the vibration switch', () {
      final s = AppSettings(store: MemorySettingsStore());
      addTearDown(s.dispose);
      s.setVolume(0.3);
      expect(SfxService.instance.masterVolume.value, 0.3);
      s.setSoundOn(false);
      expect(SfxService.instance.muted.value, isTrue);
      s.setVibration(false);
      expect(Haptics.enabled, isFalse);
      s.resetToDefaults();
      expect(SfxService.instance.masterVolume.value, 1);
      expect(SfxService.instance.muted.value, isFalse);
      expect(Haptics.enabled, isTrue);
    });

    test('the speaker button in a game changes the setting too', () async {
      final store = MemorySettingsStore();
      final s = AppSettings(store: store);
      addTearDown(s.dispose);
      SfxService.instance.muted.value = true; // tapped in a game
      expect(s.soundOn, isFalse);
      await s.saved;
      expect((await store.load())['sound'], isFalse);
    });
  });

  group('Haptics', () {
    testWidgets('buzz only while vibration is on', (tester) async {
      final calls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            calls.add(call.arguments as String);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      Haptics.selection();
      Haptics.light();
      Haptics.medium();
      Haptics.heavy();
      expect(calls, hasLength(4));

      calls.clear();
      Haptics.enabled = false;
      Haptics.selection();
      Haptics.light();
      Haptics.medium();
      Haptics.heavy();
      expect(calls, isEmpty);
    });
  });

  group('the Settings screen', () {
    late AppSettings settings;

    Future<void> pumpSettings(WidgetTester tester) async {
      settings = AppSettings(store: MemorySettingsStore());
      addTearDown(settings.dispose);
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: funzyTheme(),
          home: SettingsScreen(settings: settings),
        ),
      );
      await tester.pump();
    }

    Finder sliderIn(String key) => find.descendant(
      of: find.byKey(Key(key)),
      matching: find.byType(Slider),
    );
    Finder switchIn(String key) => find.descendant(
      of: find.byKey(Key(key)),
      matching: find.byType(Switch),
    );

    testWidgets('shows sound, vibration, difficulty and the Fighters buttons', (
      tester,
    ) async {
      await pumpSettings(tester);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.byKey(const Key('settings-sound')), findsOneWidget);
      expect(find.byKey(const Key('settings-volume')), findsOneWidget);
      expect(find.byKey(const Key('settings-vibration')), findsOneWidget);
      for (final d in Difficulty.values) {
        expect(find.byKey(ValueKey('settings-${d.name}')), findsOneWidget);
      }
      expect(find.byKey(const Key('settings-opacity')), findsOneWidget);
      expect(find.text('100%'), findsOneWidget, reason: 'volume starts full');
    });

    testWidgets('the vibration switch turns vibration off and on', (
      tester,
    ) async {
      await pumpSettings(tester);
      await tester.tap(switchIn('settings-vibration'));
      await tester.pump();
      expect(settings.vibration, isFalse);
      expect(Haptics.enabled, isFalse);
      await tester.tap(switchIn('settings-vibration'));
      await tester.pump();
      expect(settings.vibration, isTrue);
    });

    testWidgets('the volume slider sets the volume', (tester) async {
      await pumpSettings(tester);
      await tester.tap(sliderIn('settings-volume')); // the middle
      await tester.pump();
      expect(settings.volume, closeTo(0.5, 0.12));
      expect(SfxService.instance.masterVolume.value, settings.volume);
      expect(find.text('${(settings.volume * 100).round()}%'), findsWidgets);
    });

    testWidgets('turning sound off greys the volume out', (tester) async {
      await pumpSettings(tester);
      expect(
        tester.widget<Slider>(sliderIn('settings-volume')).onChanged,
        isNotNull,
      );
      await tester.tap(switchIn('settings-sound'));
      await tester.pump();
      expect(settings.soundOn, isFalse);
      expect(SfxService.instance.muted.value, isTrue);
      expect(
        tester.widget<Slider>(sliderIn('settings-volume')).onChanged,
        isNull,
      );
    });

    testWidgets('a difficulty can be chosen', (tester) async {
      await pumpSettings(tester);
      await tester.tap(find.byKey(const ValueKey('settings-hard')));
      await tester.pump();
      expect(settings.difficulty, Difficulty.hard);
      expect(
        tester
            .widget<ChoiceChip>(find.byKey(const ValueKey('settings-hard')))
            .selected,
        isTrue,
      );
    });

    testWidgets('the Fighters button opacity slider works', (tester) async {
      await pumpSettings(tester);
      await tester.tap(sliderIn('settings-opacity'));
      await tester.pump();
      expect(settings.controlOpacity, closeTo(0.65, 0.12));
    });

    testWidgets('Reset puts everything back', (tester) async {
      await pumpSettings(tester);
      settings
        ..setVolume(0.2)
        ..setVibration(false)
        ..setDifficulty(Difficulty.hard);
      await tester.pump();
      await tester.tap(find.byKey(const Key('settings-reset')));
      await tester.pump();
      expect(settings.volume, 1);
      expect(settings.vibration, isTrue);
      expect(settings.difficulty, Difficulty.medium);
      expect(find.text('Settings reset'), findsOneWidget);
    });

    testWidgets('the home screen has a way in', (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: funzyTheme(),
          home: HomeScreen(nameStore: MemoryNameStore()),
        ),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('openSettings')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(SettingsScreen), findsOneWidget);
    });
  });
}
