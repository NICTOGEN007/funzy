import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funzy/ui/phone_frame.dart';

void main() {
  Future<double> widthAt(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => PhoneFrame(child: child),
        home: const SizedBox.expand(key: ValueKey('content')),
      ),
    );
    return tester.getSize(find.byKey(const ValueKey('content'))).width;
  }

  testWidgets('a tall window keeps the phone layout in the middle', (
    tester,
  ) async {
    expect(await widthAt(tester, const Size(1000, 800)), phoneMaxWidth);
    expect(await widthAt(tester, const Size(1400, 1000)), phoneMaxWidth);
  });

  testWidgets('a portrait phone gets all of its width', (tester) async {
    expect(await widthAt(tester, const Size(400, 800)), 400);
    expect(await widthAt(tester, const Size(360, 640)), 360);
  });

  testWidgets('a phone held sideways is not squeezed into a strip', (
    tester,
  ) async {
    // This is what made Funzy Fighters tiny on a real phone.
    expect(await widthAt(tester, const Size(835, 386)), 835);
    expect(await widthAt(tester, const Size(926, 428)), 926);
  });
}
