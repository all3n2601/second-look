import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:second_look/core/haptics.dart';
import 'package:second_look/data/settings_repo.dart';
import 'package:second_look/providers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <String>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            calls.add(call.arguments as String);
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  Future<void> run(
    WidgetTester tester,
    AppSettings s,
    void Function(WidgetRef) f,
  ) async {
    late WidgetRef captured;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [initialSettingsProvider.overrideWithValue(s)],
        child: Consumer(
          builder: (_, ref, _) {
            captured = ref;
            return const SizedBox();
          },
        ),
      ),
    );
    f(captured);
  }

  testWidgets('fires tap, success and warn haptics when enabled', (
    tester,
  ) async {
    await run(tester, const AppSettings(), (ref) {
      tapHaptic(ref);
      successHaptic(ref);
      warnHaptic(ref);
    });
    expect(calls, [
      'HapticFeedbackType.selectionClick',
      'HapticFeedbackType.mediumImpact',
      'HapticFeedbackType.heavyImpact',
    ]);
  });

  testWidgets('is a no-op when haptics are off', (tester) async {
    await run(tester, const AppSettings(haptics: false), (ref) {
      tapHaptic(ref);
      successHaptic(ref);
      warnHaptic(ref);
    });
    expect(calls, isEmpty);
  });
}
