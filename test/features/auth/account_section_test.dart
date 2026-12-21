import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:second_look/app.dart';
import 'package:second_look/data/auth_repo.dart';
import 'package:second_look/features/auth/login_screen.dart';
import 'package:second_look/features/settings/settings_screen.dart';
import 'package:second_look/features/settings/settings_sections.dart';
import 'package:second_look/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/load_fonts.dart';
import 'auth_harness.dart';
import 'fake_auth_repo.dart';

Future<void> _openSettings(WidgetTester tester) async {
  unawaited(appContainer(tester).read(routerProvider).push('/settings'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadAppFonts);
  setUp(() => SharedPreferences.setMockInitialValues({'entry_chosen': true}));

  testWidgets('the Account section is the first group in Settings', (
    tester,
  ) async {
    await pumpAuthApp(tester, FakeAuthRepo(), chosen: true);
    await _openSettings(tester);
    final account = tester.getTopLeft(find.text('Account'));
    final scanning = tester.getTopLeft(find.text('Scanning'));
    expect(account.dy, lessThan(scanning.dy));
  });

  testWidgets('signed in: shows the email and signs out after confirming', (
    tester,
  ) async {
    final repo = FakeAuthRepo(
      user: const AuthUser(id: 'u1', email: 'me@example.com'),
    );
    await pumpAuthApp(tester, repo, chosen: true);
    await _openSettings(tester);
    expect(find.text('me@example.com'), findsOneWidget);
    expect(find.text('Signed in'), findsOneWidget);
    expect(find.text('Sign in or create account'), findsNothing);

    await tester.tap(find.byKey(AccountSection.signOutKey));
    await tester.pumpAndSettle();
    expect(find.text('Sign out?'), findsOneWidget);
    expect(repo.signOuts, 0, reason: 'nothing happens before confirming');

    await tester.tap(find.text('Sign out').last);
    await tester.pumpAndSettle();
    expect(repo.signOuts, 1);
    expect(find.byType(LoginScreen), findsOneWidget);
    final c = appContainer(tester);
    expect(c.read(onboardedProvider), isFalse);
    await tester.pump();
    expect(
      (await SharedPreferences.getInstance()).getBool('entry_chosen'),
      isFalse,
    );
    // A signed-out person can pick again: guest goes to Scan.
    await tester.tap(find.byKey(LoginScreen.guestKey));
    await tester.pumpAndSettle();
    expect(find.byType(AppShell), findsOneWidget);
  });

  testWidgets('cancelling the sign-out confirm keeps the session', (
    tester,
  ) async {
    final repo = FakeAuthRepo(
      user: const AuthUser(id: 'u1', email: 'me@example.com'),
    );
    await pumpAuthApp(tester, repo, chosen: true);
    await _openSettings(tester);
    await tester.tap(find.byKey(AccountSection.signOutKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stay signed in'));
    await tester.pumpAndSettle();
    expect(repo.signOuts, 0);
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('me@example.com'), findsOneWidget);
  });

  testWidgets('guest: note plus a button that opens the login screen', (
    tester,
  ) async {
    await pumpAuthApp(tester, FakeAuthRepo(), chosen: true);
    await _openSettings(tester);
    expect(find.text('You are using Second Look as a guest'), findsOneWidget);
    await tester.tap(find.byKey(AccountSection.signInKey));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(LoginScreen).evaluate().length, 1);
    final screen = tester.widget<LoginScreen>(find.byType(LoginScreen));
    expect(screen.fromSettings, isTrue);
  });

  testWidgets('accounts not configured: calm note, no sign-in button', (
    tester,
  ) async {
    await pumpAuthApp(tester, const OfflineAuthRepo(), chosen: true);
    await _openSettings(tester);
    expect(find.text('You are using Second Look as a guest'), findsOneWidget);
    expect(find.textContaining('Accounts are not set up'), findsOneWidget);
    expect(find.byKey(AccountSection.signInKey), findsNothing);
  });
}
