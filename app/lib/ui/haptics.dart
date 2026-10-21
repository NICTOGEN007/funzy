import 'package:flutter/services.dart';

/// Every buzz in the app goes through here, so the Settings switch can turn
/// them all off at once.
abstract final class Haptics {
  /// Off when the player turns vibration off in Settings.
  static bool enabled = true;

  /// A tick: a tap on something small.
  static void selection() {
    if (enabled) HapticFeedback.selectionClick();
  }

  static void light() {
    if (enabled) HapticFeedback.lightImpact();
  }

  static void medium() {
    if (enabled) HapticFeedback.mediumImpact();
  }

  static void heavy() {
    if (enabled) HapticFeedback.heavyImpact();
  }
}
