import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funzy/audio/sfx.dart';
import 'package:funzy/games/fighter/view.dart';
import 'package:funzy/lobby/room_controller.dart';
import 'package:funzy/lobby/room_screen.dart';
import 'package:funzy/ui/phone_frame.dart';
import 'package:funzy/ui/theme.dart';
import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';

/// Stands in for the fighting rules so a test can show any moment.
class _Script {
  String phase = 'intro';
  int round = 1;
  double clock = 60;
  List<double> hp = [100, 100];
  List<int> combo = [0, 0];
  List<int> rounds = [0, 0];
  int roundWinner = -1;
  List<int> style = [0, 1];
  List<bool> locked = [false, false];
  final actions = <Map<String, dynamic>>[];

  Map<String, dynamic> stateFor(String id, List<String> ids) => {
    't': 1.0,
    'me': ids.indexOf(id),
    'target': 2,
    'round': round,
    'phase': phase,
    'left': 1.0,
    'clock': clock,
    'roundWinner': roundWinner,
    'fighters': [
      for (final (i, fid) in ids.indexed)
        {
          'id': fid,
          'x': i == 0 ? 0.8 : 1.6,
          'y': 0.0,
          'vx': 0.0,
          'vy': 0.0,
          'face': i == 0 ? 1 : -1,
          's': 'idle',
          'm': '',
          't': 0.0,
          'cr': false,
          'hp': hp[i],
          'mt': 20.0,
          'cb': combo[i],
          'rw': rounds[i],
          'dk': false,
          'st': style[i],
          'mh': 100,
          'lk': locked[i],
        },
    ],
    'fireballs': <Object>[],
    'events': <Object>[],
  };
}

class _ScriptedFighters extends GameDefinition {
  _ScriptedFighters(this.script);
  final _Script script;
  @override
  String get id => 'fighters';
  @override
  String get name => 'Funzy Fighters';
  @override
  int get minPlayers => 2;
  @override
  int get maxPlayers => 2;
  @override
  SyncMode get syncMode => SyncMode.realtime;
  @override
  int get tickHz => 30;
  @override
  GameLogic createLogic(
    List<PlayerInfo> players,
    int seed,
    Map<String, dynamic> options,
  ) => _ScriptedLogic(script, [for (final p in players) p.id]);
}

class _ScriptedLogic extends GameLogic {
  _ScriptedLogic(this.script, this.ids);
  final _Script script;
  final List<String> ids;
  @override
  GameResult? get result => null;
  @override
  void onAction(String playerId, Map<String, dynamic> action) =>
      script.actions.add(action);
  @override
  Map<String, dynamic> stateFor(String playerId) =>
      script.stateFor(playerId, ids);
}

class Room {
  Room(this.host, this.hostClient, this.guests, this.controller);
  final RoomHost host;
  final RoomClient hostClient;
  final List<RoomClient> guests;
  final RoomController controller;
}

Future<void> settle(WidgetTester tester, [int ms = 120]) async {
  await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
  await tester.pump();
}

Future<Room> openRoom(
  WidgetTester tester,
  int players, {
  GameDefinition? game,
  bool showGuest = false,
  bool phoneFrame = false,
}) async {
  late RoomHost host;
  late RoomClient hostClient;
  late List<RoomClient> guests;
  await tester.runAsync(() async {
    host = RoomHost(code: 'FGT$players', games: [game ?? const Fighters()]);
    final remote = LoopbackHostTransport();
    host.addTransport(remote);
    hostClient = host.createLocalClient('Hosty');
    guests = [
      for (var i = 1; i < players; i++)
        RoomClient(remote.createClient(), name: 'Guest$i'),
    ];
    await hostClient.connect();
    for (final g in guests) {
      await g.connect();
    }
  });
  final controller = RoomController(showGuest ? guests.first : hostClient);
  await tester.pumpWidget(
    MaterialApp(
      theme: funzyTheme(),
      // The real app wraps every screen in this; tests normally skip it.
      builder: phoneFrame ? (context, child) => PhoneFrame(child: child) : null,
      home: RoomScreen(controller: controller),
    ),
  );
  await settle(tester);
  return Room(host, hostClient, guests, controller);
}

Future<void> closeRoom(WidgetTester tester, Room r) async {
  await tester.pump(const Duration(seconds: 1));
  await tester.runAsync(() async {
    for (final g in r.guests) {
      await g.leave();
    }
    await r.hostClient.leave();
    await r.host.close();
  });
}

Future<void> startGame(WidgetTester tester, Room r) async {
  r.hostClient.pickGame('fighters');
  for (final g in r.guests) {
    g.setReady(true);
  }
  await settle(tester);
  r.hostClient.startGame();
  await settle(tester);
  await settle(tester);
}

void main() {
  setUpAll(() => SfxService.instance.enabled = false);

  group('lobby', () {
    testWidgets('host picks rounds and swaps sides; guests see both', (
      tester,
    ) async {
      final r = await openRoom(tester, 2);
      r.hostClient.pickGame('fighters');
      await settle(tester);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('swap-sides')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Best of 3'), findsOneWidget);
      expect(find.text('Left side'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey('rounds-3')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('rounds-3')));
      await settle(tester);
      expect(r.hostClient.options['roundsToWin'], 3);
      expect(r.guests.first.options['roundsToWin'], 3);

      final ids = [for (final p in r.hostClient.players) p.id];
      await tester.ensureVisible(find.byKey(const ValueKey('swap-sides')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('swap-sides')));
      await settle(tester);
      expect(r.hostClient.options['seats'], [ids[1], ids[0]]);
      await closeRoom(tester, r);
    });

    testWidgets('only two players can fight', (tester) async {
      final r = await openRoom(tester, 3);
      r.hostClient.pickGame('fighters');
      for (final g in r.guests) {
        g.setReady(true);
      }
      await settle(tester);
      expect(find.text('Funzy Fighters needs 2 players'), findsOneWidget);
      await closeRoom(tester, r);
    });

    testWidgets('a guest cannot change the rounds', (tester) async {
      final r = await openRoom(tester, 2, showGuest: true);
      r.hostClient.pickGame('fighters');
      await settle(tester);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('rounds-1')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        tester
            .widget<ChoiceChip>(find.byKey(const ValueKey('rounds-1')))
            .onSelected,
        isNull,
      );
      expect(find.byKey(const ValueKey('swap-sides')), findsNothing);
      await closeRoom(tester, r);
    });
  });

  group('screen', () {
    testWidgets('intro: round banner, names, clock, controls', (tester) async {
      final script = _Script();
      final r = await openRoom(tester, 2, game: _ScriptedFighters(script));
      await startGame(tester, r);
      expect(find.byType(FighterView), findsOneWidget);
      expect(find.text('ROUND 1'), findsNWidgets(2)); // banner and HUD label
      expect(find.byKey(const ValueKey('name-0')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('name-0'))).data,
        'You',
      );
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('name-1'))).data,
        'Guest1',
      );
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('fighter-clock'))).data,
        '60',
      );
      for (final k in [
        'left',
        'right',
        'down',
        'jump',
        'punch',
        'kick',
        'block',
        'special',
      ]) {
        expect(find.byKey(ValueKey('btn-$k')), findsOneWidget, reason: k);
      }
      await closeRoom(tester, r);
    });

    testWidgets(
      'touch: holding right sends input, release clears it; punch presses',
      (tester) async {
        final script = _Script()..phase = 'fight';
        final r = await openRoom(tester, 2, game: _ScriptedFighters(script));
        await startGame(tester, r);
        script.actions.clear();

        final hold = await tester.startGesture(
          tester.getCenter(find.byKey(const ValueKey('btn-right'))),
        );
        await settle(tester);
        expect(script.actions.last, {
          'type': 'input',
          'l': false,
          'r': true,
          'd': false,
          'b': false,
        });

        // A second finger taps punch while the first is still down.
        await tester.tap(find.byKey(const ValueKey('btn-punch')));
        await settle(tester);
        expect(script.actions.last, {'type': 'press', 'btn': 'punch'});

        await hold.up();
        await settle(tester);
        expect(script.actions.last, {
          'type': 'input',
          'l': false,
          'r': false,
          'd': false,
          'b': false,
        });

        await tester.tap(find.byKey(const ValueKey('btn-jump')));
        await tester.tap(find.byKey(const ValueKey('btn-kick')));
        await tester.tap(find.byKey(const ValueKey('btn-special')));
        await tester.tap(find.byKey(const ValueKey('btn-grab')));
        await settle(tester);
        final presses = [
          for (final a in script.actions)
            if (a['type'] == 'press') a['btn'],
        ];
        expect(
          presses,
          containsAll(['punch', 'jump', 'kick', 'special', 'grab']),
        );
        await closeRoom(tester, r);
      },
    );

    testWidgets('keyboard: A/D/S/L hold, W/J/K/U press', (tester) async {
      final script = _Script()..phase = 'fight';
      final r = await openRoom(tester, 2, game: _ScriptedFighters(script));
      await startGame(tester, r);
      script.actions.clear();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyD);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyS);
      await settle(tester);
      expect(script.actions.last, {
        'type': 'input',
        'l': false,
        'r': true,
        'd': true,
        'b': false,
      });
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyD);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyS);
      await settle(tester);
      expect(script.actions.last, {
        'type': 'input',
        'l': false,
        'r': false,
        'd': false,
        'b': false,
      });

      for (final key in [
        LogicalKeyboardKey.keyW,
        LogicalKeyboardKey.keyJ,
        LogicalKeyboardKey.keyK,
        LogicalKeyboardKey.keyU,
      ]) {
        await tester.sendKeyEvent(key);
      }
      await settle(tester);
      expect(
        [
          for (final a in script.actions)
            if (a['type'] == 'press') a['btn'],
        ],
        ['jump', 'punch', 'kick', 'special'],
      );
      await closeRoom(tester, r);
    });

    testWidgets('combo counter shows on the attacker\'s side; KO banner', (
      tester,
    ) async {
      final script = _Script()..phase = 'fight';
      final r = await openRoom(tester, 2, game: _ScriptedFighters(script));
      await startGame(tester, r);
      expect(find.byKey(const ValueKey('combo')), findsNothing);

      script
        ..combo = [0, 3]
        ..hp = [100, 70];
      await settle(tester);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('combo'))).data,
        '3 HIT COMBO!',
      );

      script
        ..phase = 'ko'
        ..hp = [100, 0]
        ..clock = 31
        ..roundWinner = 0
        ..rounds = [1, 0]
        ..combo = [0, 0];
      await settle(tester);
      expect(find.text('K.O.!'), findsOneWidget);
      expect(find.text('You won the round'), findsOneWidget);

      script
        ..phase = 'ko'
        ..clock = 0
        ..hp = [40, 60]
        ..roundWinner = 1;
      await settle(tester);
      expect(find.text('TIME!'), findsOneWidget);
      expect(find.text('Guest1 won the round'), findsOneWidget);
      await closeRoom(tester, r);
    });

    for (final size in [
      const Size(309, 327),
      const Size(400, 800),
      const Size(900, 500),
    ]) {
      testWidgets('fits ${size.width.toInt()}x${size.height.toInt()}', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final script = _Script();
        final r = await openRoom(tester, 2, game: _ScriptedFighters(script));
        await startGame(tester, r);
        expect(find.byType(FighterView), findsOneWidget);
        expect(tester.takeException(), isNull);
        await closeRoom(tester, r);
      });
    }
  });

  group('select', () {
    testWidgets(
      'shows the four fighters; tapping one picks it, lock in locks',
      (tester) async {
        final script = _Script()..phase = 'select';
        final r = await openRoom(tester, 2, game: _ScriptedFighters(script));
        await startGame(tester, r);
        expect(find.text('CHOOSE YOUR FIGHTER'), findsOneWidget);
        for (final s in fighterStyles) {
          expect(find.byKey(ValueKey('fighter-card-${s.id}')), findsOneWidget);
        }
        expect(find.byKey(const ValueKey('select-countdown')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('btn-punch')),
          findsNothing,
          reason: 'no fight controls yet',
        );
        script.actions.clear();
        await tester.tap(find.byKey(const ValueKey('fighter-card-volt')));
        await settle(tester);
        expect(script.actions.last, {'type': 'pick', 'fighter': 'volt'});
        await tester.tap(find.byKey(const ValueKey('lock-in')));
        await settle(tester);
        expect(script.actions.last, {'type': 'lock'});
        await closeRoom(tester, r);
      },
    );

    testWidgets('once locked you cannot pick or lock again', (tester) async {
      final script = _Script()
        ..phase = 'select'
        ..locked = [true, false];
      final r = await openRoom(tester, 2, game: _ScriptedFighters(script));
      await startGame(tester, r);
      expect(find.text('LOCKED IN'), findsOneWidget);
      script.actions.clear();
      await tester.tap(find.byKey(const ValueKey('fighter-card-brute')));
      await tester.tap(find.byKey(const ValueKey('lock-in')));
      await settle(tester);
      expect(script.actions, isEmpty);
      await closeRoom(tester, r);
    });

    testWidgets('the other player is shown on the fighter they hold', (
      tester,
    ) async {
      final script = _Script()
        ..phase = 'select'
        ..style = [0, 3]
        ..locked = [false, true];
      final r = await openRoom(tester, 2, game: _ScriptedFighters(script));
      await startGame(tester, r);
      // The guest is seat 1 and sits on Volt, locked in; the host is seat 0.
      expect(find.textContaining('✓'), findsOneWidget);
      await closeRoom(tester, r);
    });

    for (final size in const [
      Size(309, 327),
      Size(400, 800),
      Size(836, 386),
      Size(900, 500),
    ]) {
      testWidgets('fits ${size.width.toInt()}x${size.height.toInt()}', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final r = await openRoom(
          tester,
          2,
          game: _ScriptedFighters(_Script()..phase = 'select'),
        );
        await startGame(tester, r);
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('lock-in')), findsOneWidget);
        await closeRoom(tester, r);
      });
    }
  });

  group('landscape', () {
    testWidgets('sideways: the arena fills the screen, buttons float on it', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 380);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final r = await openRoom(tester, 2, game: _ScriptedFighters(_Script()));
      await startGame(tester, r);
      expect(tester.takeException(), isNull);
      final stage = tester.getRect(find.byKey(const ValueKey('fighter-stage')));
      Offset at(String k) => tester.getCenter(find.byKey(ValueKey('btn-$k')));
      for (final k in ['left', 'right', 'down', 'jump']) {
        expect(at(k).dx, lessThan(stage.center.dx), reason: k);
        expect(stage.contains(at(k)), isTrue, reason: '$k floats on the arena');
      }
      for (final k in ['punch', 'kick', 'block', 'special']) {
        expect(at(k).dx, greaterThan(stage.center.dx), reason: k);
        expect(stage.contains(at(k)), isTrue, reason: '$k floats on the arena');
      }
      final body = tester.getRect(find.byType(FighterView));
      expect(stage.width, closeTo(body.width, 1));
      expect(stage.height, closeTo(body.height, 1));
      expect(stage.height, greaterThan(300), reason: 'the stage gets it all');
      await closeRoom(tester, r);
    });

    Future<List<List<String>>> record(WidgetTester tester) async {
      final calls = <List<String>>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'SystemChrome.setPreferredOrientations') {
            calls.add((call.arguments as List).cast<String>());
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
      return calls;
    }

    testWidgets('a phone is turned sideways for the fight, then freed', (
      tester,
    ) async {
      final calls = await record(tester);
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final r = await openRoom(tester, 2, game: _ScriptedFighters(_Script()));
      expect(calls, isEmpty, reason: 'the lobby stays as the phone is held');
      await startGame(tester, r);
      expect(calls.single, [
        'DeviceOrientation.landscapeLeft',
        'DeviceOrientation.landscapeRight',
      ]);
      // The match ends (the opponent quits). The screen first shows the end,
      // then stands the phone upright again.
      await tester.runAsync(() => r.guests.first.leave());
      await settle(tester);
      expect(calls, hasLength(1), reason: 'not rotated mid-celebration');
      await tester.pump(const Duration(seconds: 2));
      expect(calls.last, [
        'DeviceOrientation.portraitUp',
        'DeviceOrientation.portraitDown',
      ]);
      await tester.pumpWidget(const SizedBox()); // leave the room
      expect(calls.last, isEmpty, reason: 'rotation is the system\'s again');
      // Must be undone before the test ends, not in a tear-down.
      debugDefaultTargetPlatformOverride = null;
      await closeRoom(tester, r);
    });

    testWidgets('on a landscape phone the stage is big, not a postage stamp', (
      tester,
    ) async {
      // About a 2340x1080 phone at 2.8x, held sideways, in the real app frame.
      tester.view.physicalSize = const Size(2340, 1080);
      tester.view.devicePixelRatio = 2.8;
      addTearDown(tester.view.reset);
      final r = await openRoom(
        tester,
        2,
        game: _ScriptedFighters(_Script()),
        phoneFrame: true,
      );
      await startGame(tester, r);
      expect(tester.takeException(), isNull);
      final stage = tester.getRect(find.byKey(const ValueKey('fighter-stage')));
      final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
      expect(stage.width, greaterThan(screen.width * 0.9));
      expect(stage.height, greaterThan(screen.height * 0.8));
      // The pad is at the left edge of the screen and the buttons at the right.
      final left = tester.getCenter(find.byKey(const ValueKey('btn-left'))).dx;
      final punch = tester
          .getCenter(find.byKey(const ValueKey('btn-punch')))
          .dx;
      expect(left, lessThan(screen.width * 0.25));
      expect(punch, greaterThan(screen.width * 0.75));
      await closeRoom(tester, r);
    });

    testWidgets('a desktop is left alone', (tester) async {
      final calls = await record(tester);
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      final r = await openRoom(tester, 2, game: _ScriptedFighters(_Script()));
      await startGame(tester, r); // no rotation to lock on a desktop
      expect(calls, isEmpty);
      debugDefaultTargetPlatformOverride = null;
      await closeRoom(tester, r);
    });
  });

  testWidgets('real rules: walking and punching work end to end', (
    tester,
  ) async {
    final r = await openRoom(tester, 2);
    r.hostClient.pickGame('fighters');
    r.guests.first.setReady(true);
    await settle(tester);
    r.hostClient.startGame();
    await settle(tester);
    Map<String, dynamic> me() =>
        (r.hostClient.session!.latestState!['fighters'] as List).first;

    // First the select screen: pick the Brute, lock in; the other player too.
    expect(find.text('CHOOSE YOUR FIGHTER'), findsOneWidget);
    expect(find.byKey(const ValueKey('btn-punch')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('fighter-card-brute')));
    await settle(tester);
    expect(me()['st'], fighterStyleIndex('brute'));
    await tester.tap(find.byKey(const ValueKey('lock-in')));
    r.guests.first.session!.sendAction({'type': 'lock'});
    await settle(tester, 100);
    expect(find.text('LOCKED IN'), findsOneWidget);

    // Real time: the short beat, then the 2.2 s intro.
    await settle(tester, 3200);
    expect(r.hostClient.session!.latestState!['phase'], 'fight');
    expect(me()['mh'], 120, reason: 'the Brute is tougher');
    final x0 = me()['x'] as num;

    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyD);
    await settle(tester, 400);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyD);
    await settle(tester);
    expect(me()['x'] as num, greaterThan(x0 + 0.1));

    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await settle(tester, 60);
    final kinds = [
      for (final e in r.hostClient.session!.latestState!['events'] as List)
        e['k'],
    ];
    expect(kinds, contains('swing'));
    await closeRoom(tester, r);
  });
}
