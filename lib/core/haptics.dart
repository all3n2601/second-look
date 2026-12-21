import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';

bool _on(WidgetRef ref) => ref.read(settingsProvider).haptics;

/// Light tick for ordinary taps and toggles. No-op when haptics are off.
void tapHaptic(WidgetRef ref) {
  if (_on(ref)) HapticFeedback.selectionClick();
}

/// Confirmation for a completed action ("I dropped it off"). Not for hazards.
void successHaptic(WidgetRef ref) {
  if (_on(ref)) HapticFeedback.mediumImpact();
}

/// Firm tap for warnings and hazardous results.
void warnHaptic(WidgetRef ref) {
  if (_on(ref)) HapticFeedback.heavyImpact();
}
