import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:second_look/app.dart';
import 'package:second_look/data/scan_cache.dart';
import 'package:second_look/features/scan/camera_gateway.dart';
import 'package:second_look/providers.dart';

import 'support/fakes.dart';

void main() {
  testWidgets('app shows Scan and My impact tabs', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cameraGatewayProvider.overrideWithValue(FakeCameraGateway()),
          scanCacheProvider.overrideWithValue(InMemoryScanCache()),
        ],
        child: const SecondLookApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Scan'), findsWidgets);
    expect(find.text('My impact'), findsOneWidget);
  });
}
