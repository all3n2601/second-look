import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:second_look/app.dart';
import 'package:second_look/data/auth_repo.dart';
import 'package:second_look/data/diversion_repo.dart';
import 'package:second_look/data/scan_cache.dart';
import 'package:second_look/features/scan/camera_gateway.dart';
import 'package:second_look/providers.dart';

import '../../support/fakes.dart';

/// The real app with fakes for the camera, data and accounts.
Widget authApp(AuthRepo repo, {String start = '/scan', bool chosen = false}) =>
    ProviderScope(
      overrides: [
        authRepoProvider.overrideWithValue(repo),
        initialRouteProvider.overrideWithValue(start),
        initialEntryChosenProvider.overrideWithValue(chosen),
        cameraGatewayProvider.overrideWithValue(FakeCameraGateway()),
        ruleBookProvider.overrideWith((ref) => loadRuleBook()),
        scanCacheProvider.overrideWithValue(InMemoryScanCache()),
        diversionRepoProvider.overrideWithValue(InMemoryDiversionRepo()),
      ],
      child: const SecondLookApp(),
    );

Future<void> pumpAuthApp(
  WidgetTester tester,
  AuthRepo repo, {
  String start = '/scan',
  bool chosen = false,
  Size size = const Size(390, 1300),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(authApp(repo, start: start, chosen: chosen));
  await tester.pumpAndSettle();
}

ProviderContainer appContainer(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(SecondLookApp)));
