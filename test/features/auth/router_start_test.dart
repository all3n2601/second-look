import 'package:flutter_test/flutter_test.dart';
import 'package:second_look/app.dart';
import 'package:second_look/data/auth_repo.dart';
import 'package:second_look/features/auth/login_screen.dart';
import 'package:second_look/features/scan/scan_screen.dart';
import 'package:second_look/features/splash/splash_screen.dart';
import 'package:second_look/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/load_fonts.dart';
import 'auth_harness.dart';
import 'fake_auth_repo.dart';

Future<void> _finishSplash(WidgetTester tester) async {
  expect(find.byType(SplashScreen), findsOneWidget);
  await tester.tap(find.byKey(SplashScreen.tapKey));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadAppFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the default router still starts on /scan', () {
    expect(buildRouter().routeInformationProvider.value.uri.path, '/scan');
  });

  testWidgets('first run: splash, then the login screen', (tester) async {
    await pumpAuthApp(tester, FakeAuthRepo(), start: '/splash');
    // The splash is still on screen (it has not finished by itself yet or is
    // skipped by a tap); either way it must end on /login.
    if (find.byType(SplashScreen).evaluate().isNotEmpty) {
      await _finishSplash(tester);
    }
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(ScanScreen), findsNothing);
  });

  testWidgets('entry already chosen: splash goes straight to /scan', (
    tester,
  ) async {
    await pumpAuthApp(tester, FakeAuthRepo(), start: '/splash', chosen: true);
    if (find.byType(SplashScreen).evaluate().isNotEmpty) {
      await _finishSplash(tester);
    }
    expect(find.byType(AppShell), findsOneWidget);
    expect(find.byType(LoginScreen), findsNothing);
  });

  testWidgets('a restored session skips login even without the flag', (
    tester,
  ) async {
    final repo = FakeAuthRepo(
      user: const AuthUser(id: 'u', email: 'a@b.co'),
    );
    await pumpAuthApp(tester, repo, start: '/splash');
    if (find.byType(SplashScreen).evaluate().isNotEmpty) {
      await _finishSplash(tester);
    }
    expect(find.byType(AppShell), findsOneWidget);
  });

  testWidgets('signed-in people never land on /login', (tester) async {
    final repo = FakeAuthRepo(
      user: const AuthUser(id: 'u', email: 'a@b.co'),
    );
    await pumpAuthApp(tester, repo, start: '/login');
    expect(find.byType(LoginScreen), findsNothing);
    expect(find.byType(AppShell), findsOneWidget);
  });

  testWidgets('guests can still open /login on purpose', (tester) async {
    await pumpAuthApp(tester, FakeAuthRepo(), start: '/login');
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('tests that start on /scan are unaffected', (tester) async {
    await pumpAuthApp(tester, const OfflineAuthRepo());
    expect(find.byType(AppShell), findsOneWidget);
    expect(appContainer(tester).read(onboardedProvider), isFalse);
  });
}
