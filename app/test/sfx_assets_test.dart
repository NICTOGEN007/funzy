import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:funzy/audio/sfx.dart';

void main() {
  // The loader stops at the first sound it can't read, which would silence
  // every sound after it. So each one must exist.
  test('every sound effect has its wav in assets/sfx', () {
    for (final sfx in Sfx.values) {
      expect(
        File('assets/sfx/${sfx.name}.wav').existsSync(),
        isTrue,
        reason: 'missing assets/sfx/${sfx.name}.wav',
      );
    }
  });
}
