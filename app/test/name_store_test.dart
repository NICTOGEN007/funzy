import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funzy/audio/sfx.dart';
import 'package:funzy/lobby/home_screen.dart';
import 'package:funzy/lobby/name_store.dart';
import 'package:funzy/ui/theme.dart';

void main() {
  setUpAll(() => SfxService.instance.enabled = false);

  group('FileNameStore', () {
    late Directory dir;
    late FileNameStore store;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('funzy-name');
      store = FileNameStore(file: () async => File('${dir.path}/name.txt'));
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('there is no name until one is saved', () async {
      expect(await store.load(), isNull);
    });

    test('a saved name comes back, trimmed, and can be changed', () async {
      await store.save('  Fahad ');
      expect(await store.load(), 'Fahad');
      await store.save('Ana');
      expect(await store.load(), 'Ana');
    });

    test('an empty name counts as none', () async {
      await store.save('Fahad');
      await store.save('   ');
      expect(await store.load(), isNull);
    });

    test('a file that cannot be used never throws', () async {
      final broken = FileNameStore(
        file: () async => File('${dir.path}/missing-folder/name.txt'),
      );
      await broken.save('Fahad'); // can't write; must not throw
      expect(await broken.load(), isNull);
    });
  });

  group('the home screen', () {
    Future<void> pumpHome(WidgetTester tester, NameStore store) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: funzyTheme(),
          home: HomeScreen(nameStore: store),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    testWidgets('opens with the remembered name', (tester) async {
      await pumpHome(tester, MemoryNameStore('Fahad'));
      expect(find.text('Fahad'), findsOneWidget);
      expect(find.text('Player'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('opens as Player when nothing is saved', (tester) async {
      await pumpHome(tester, MemoryNameStore());
      expect(find.text('Player'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a name that is typed is saved for next time', (tester) async {
      final store = MemoryNameStore();
      await pumpHome(tester, store);
      await tester.enterText(
        find.widgetWithText(TextField, 'Player').first,
        'Ana',
      );
      await tester.pump();
      expect(await store.load(), 'Ana');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a slow load does not overwrite what was already typed', (
      tester,
    ) async {
      final store = _SlowStore('Saved');
      await pumpHome(tester, store);
      await tester.enterText(
        find.widgetWithText(TextField, 'Player').first,
        'Typed',
      );
      store.finish();
      await tester.pump();
      await tester.pump();
      expect(find.text('Typed'), findsOneWidget);
      expect(find.text('Saved'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });
}

/// A store whose load answers only when told to.
class _SlowStore implements NameStore {
  _SlowStore(this._name);

  final String _name;
  final _answer = Completer<String?>();

  @override
  Future<String?> load() => _answer.future;

  void finish() => _answer.complete(_name);

  @override
  Future<void> save(String name) async {}
}
