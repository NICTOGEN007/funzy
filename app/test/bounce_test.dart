import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funzy/audio/sfx.dart';
import 'package:funzy/lobby/game_tile.dart';
import 'package:funzy/ui/bounce.dart';
import 'package:funzy/ui/theme.dart';

class _NoArt extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {}
  @override
  bool shouldRepaint(_NoArt old) => false;
}

double _scaleOf(WidgetTester tester, Finder inside) => tester
    .widget<AnimatedScale>(
      find.ancestor(of: inside, matching: find.byType(AnimatedScale)).first,
    )
    .scale;

void main() {
  setUpAll(() => SfxService.instance.enabled = false);

  Widget app(Widget child) => MaterialApp(
    theme: funzyTheme(),
    home: Scaffold(body: Center(child: child)),
  );

  group('Bounce', () {
    testWidgets('squishes while pressed and springs back on release', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(
        app(
          Bounce(
            child: FilledButton(
              onPressed: () => taps++,
              child: const Text('Go'),
            ),
          ),
        ),
      );
      final button = find.text('Go');
      expect(_scaleOf(tester, button), 1);

      final g = await tester.startGesture(tester.getCenter(button));
      await tester.pump();
      expect(_scaleOf(tester, button), lessThan(1));
      await tester.pump(const Duration(milliseconds: 200));
      final pressed = tester
          .widget<ScaleTransition>(
            find
                .ancestor(of: button, matching: find.byType(ScaleTransition))
                .first,
          )
          .scale
          .value;
      expect(pressed, closeTo(0.94, 0.01));

      await g.up();
      await tester.pump();
      expect(_scaleOf(tester, button), 1);
      expect(taps, 1, reason: 'the button inside still gets its tap');
      await tester.pump(const Duration(seconds: 1)); // let it settle
    });

    testWidgets('a disabled child does not squish', (tester) async {
      await tester.pumpWidget(
        app(
          const Bounce(
            enabled: false,
            child: FilledButton(onPressed: null, child: Text('Nope')),
          ),
        ),
      );
      final g = await tester.startGesture(tester.getCenter(find.text('Nope')));
      await tester.pump();
      expect(_scaleOf(tester, find.text('Nope')), 1);
      await g.up();
    });

    testWidgets('dragging away lets go without a tap', (tester) async {
      await tester.pumpWidget(
        app(
          Bounce(
            child: FilledButton(onPressed: () {}, child: const Text('Drag')),
          ),
        ),
      );
      final g = await tester.startGesture(tester.getCenter(find.text('Drag')));
      await tester.pump();
      expect(_scaleOf(tester, find.text('Drag')), lessThan(1));
      await g.moveBy(const Offset(0, 80)); // a scroll, not a tap
      await tester.pump();
      expect(_scaleOf(tester, find.text('Drag')), 1);
      await g.up();
      await tester.pump(const Duration(seconds: 1));
    });
  });

  group('GameTile', () {
    Widget tile({bool selected = false, String? badge, VoidCallback? onTap}) =>
        app(
          SizedBox(
            width: 220,
            height: 280,
            child: GameTile(
              name: 'Snake Battle',
              hint: '2-6 players',
              cardColor: const Color(0xFF1E1236),
              accent: FunzyColors.primary,
              buildArt: (_) => _NoArt(),
              selected: selected,
              badge: badge,
              onTap: onTap,
            ),
          ),
        );

    testWidgets('shows an uppercase title, the player count and a sticker', (
      tester,
    ) async {
      await tester.pumpWidget(tile(badge: 'NEW!'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('SNAKE BATTLE'), findsOneWidget);
      expect(find.text('2-6 players'), findsOneWidget);
      expect(find.text('NEW!'), findsOneWidget);
    });

    testWidgets('the check pops in only when selected', (tester) async {
      await tester.pumpWidget(tile());
      await tester.pump(const Duration(seconds: 1));
      expect(_scaleOf(tester, find.byIcon(Icons.check_rounded)), 0);

      await tester.pumpWidget(tile(selected: true));
      await tester.pump(const Duration(seconds: 1));
      expect(_scaleOf(tester, find.byIcon(Icons.check_rounded)), 1);
    });

    testWidgets('tapping calls onTap; without one it is inert', (tester) async {
      var taps = 0;
      await tester.pumpWidget(tile(onTap: () => taps++));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('SNAKE BATTLE'));
      expect(taps, 1);

      await tester.pumpWidget(tile());
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('SNAKE BATTLE'));
      expect(taps, 1);
    });

    testWidgets('reduced motion: the card is there at once and does not loop', (
      tester,
    ) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: tile(),
        ),
      );
      // No pump of time needed: it is already fully shown.
      expect(find.text('SNAKE BATTLE'), findsOneWidget);
      // Nothing keeps scheduling frames, so this settles instead of hanging.
      await tester.pumpAndSettle();
    });
  });
}
