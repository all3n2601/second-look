import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:second_look/app.dart';
import 'package:second_look/data/auth_repo.dart';
import 'package:second_look/data/diversion_repo.dart';
import 'package:second_look/data/scan_cache.dart';
import 'package:second_look/features/auth/login_screen.dart';
import 'package:second_look/features/scan/camera_gateway.dart';
import 'package:second_look/features/settings/settings_screen.dart';
import 'package:second_look/providers.dart';
import 'package:second_look/widgets/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fakes.dart';
import '../../support/load_fonts.dart';
import 'fake_auth_repo.dart';

Widget _app(AuthRepo repo, {String start = '/login', bool chosen = false}) =>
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

Future<void> _pump(
  WidgetTester tester,
  AuthRepo repo, {
  String start = '/login',
  bool chosen = false,
  Size size = const Size(390, 1300),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(repo, start: start, chosen: chosen));
  await tester.pumpAndSettle();
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(SecondLookApp)));

Future<void> _fill(
  WidgetTester tester, {
  String email = 'me@example.com',
  String password = 'longenough1',
}) async {
  await tester.enterText(find.byKey(LoginScreen.emailKey), email);
  await tester.enterText(find.byKey(LoginScreen.passwordKey), password);
}

Future<void> _submit(WidgetTester tester) async {
  await tester.tap(find.byKey(LoginScreen.submitKey));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadAppFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('shows the brand, both modes, guest link and the privacy line', (
    tester,
  ) async {
    await _pump(tester, FakeAuthRepo());
    expect(find.byType(BrandLockup), findsOneWidget);
    expect(find.text('Sign in'), findsWidgets);
    expect(find.text('Create account'), findsOneWidget);
    expect(find.text('Forgot password?'), findsOneWidget);
    expect(find.text('Continue as guest'), findsOneWidget);
    expect(
      find.text('No account needed. Guests keep everything on their phone.'),
      findsOneWidget,
    );
    final email = tester.widget<TextField>(find.byKey(LoginScreen.emailKey));
    expect(email.autofillHints, contains(AutofillHints.email));
    final pw = tester.widget<TextField>(find.byKey(LoginScreen.passwordKey));
    expect(pw.autofillHints, contains(AutofillHints.password));
    expect(pw.obscureText, isTrue);
  });

  testWidgets('show / hide password', (tester) async {
    await _pump(tester, FakeAuthRepo());
    bool obscured() => tester
        .widget<TextField>(find.byKey(LoginScreen.passwordKey))
        .obscureText;
    expect(obscured(), isTrue);
    await tester.tap(find.byKey(LoginScreen.showPasswordKey));
    await tester.pump();
    expect(obscured(), isFalse);
    await tester.tap(find.byKey(LoginScreen.showPasswordKey));
    await tester.pump();
    expect(obscured(), isTrue);
  });

  group('validation (nothing reaches the repo)', () {
    testWidgets('empty form', (tester) async {
      final repo = FakeAuthRepo();
      await _pump(tester, repo);
      await _submit(tester);
      expect(find.text('Enter your email.'), findsOneWidget);
      expect(find.text('Enter your password.'), findsOneWidget);
      expect(repo.signIns, isEmpty);
    });

    testWidgets('bad email', (tester) async {
      final repo = FakeAuthRepo();
      await _pump(tester, repo);
      await _fill(tester, email: 'not-an-email');
      await _submit(tester);
      expect(
        find.text('That email does not look right. Check it for typos.'),
        findsOneWidget,
      );
      expect(repo.signIns, isEmpty);
    });

    testWidgets('short password only matters when creating an account', (
      tester,
    ) async {
      final repo = FakeAuthRepo();
      await _pump(tester, repo);
      await tester.tap(find.text('Create account'));
      await tester.pumpAndSettle();
      expect(find.text('At least 8 characters.'), findsOneWidget);
      await _fill(tester, password: 'short');
      await _submit(tester);
      expect(find.text('Use at least 8 characters.'), findsOneWidget);
      expect(repo.signUps, isEmpty);
    });

    testWidgets('sign in does not reject a short existing password', (
      tester,
    ) async {
      final repo = FakeAuthRepo();
      await _pump(tester, repo);
      await _fill(tester, password: 'short');
      await _submit(tester);
      expect(repo.signIns, ['me@example.com']);
    });
  });

  testWidgets('every failure shows its plain-language message', (tester) async {
    for (final f in AuthFailure.values) {
      final repo = FakeAuthRepo(failure: f);
      await _pump(tester, repo);
      await _fill(tester);
      await _submit(tester);
      expect(find.text(f.message), findsOneWidget, reason: f.name);
      expect(find.byType(LoginScreen), findsOneWidget);
      // Editing a field clears the error.
      await tester.enterText(find.byKey(LoginScreen.passwordKey), 'again1234');
      await tester.pump();
      expect(find.text(f.message), findsNothing, reason: f.name);
    }
  });

  testWidgets('shows a loading state and blocks double submits', (
    tester,
  ) async {
    final hold = Completer<void>();
    final repo = FakeAuthRepo(hold: hold);
    await _pump(tester, repo);
    await _fill(tester);
    await tester.tap(find.byKey(LoginScreen.submitKey));
    await tester.pump();
    expect(
      tester.widget<PebbleButton>(find.byKey(LoginScreen.submitKey)).loading,
      isTrue,
    );
    await tester.tap(find.byKey(LoginScreen.submitKey), warnIfMissed: false);
    await tester.pump();
    expect(repo.signIns, hasLength(1));
    hold.complete();
    await tester.pumpAndSettle();
    expect(find.byType(AppShell), findsOneWidget);
  });

  testWidgets('sign in success goes to /scan, persists the flag, no way back', (
    tester,
  ) async {
    final repo = FakeAuthRepo();
    await _pump(tester, repo);
    await _fill(tester, email: '  me@example.com ');
    await _submit(tester);
    expect(repo.signIns, ['me@example.com']);
    expect(find.byType(AppShell), findsOneWidget);
    expect(find.byType(LoginScreen), findsNothing);
    final c = _container(tester);
    expect(c.read(onboardedProvider), isTrue);
    expect(c.read(routerProvider).canPop(), isFalse);
    await tester.pump();
    expect(
      (await SharedPreferences.getInstance()).getBool('entry_chosen'),
      isTrue,
    );
  });

  testWidgets('create account with a session goes to /scan', (tester) async {
    final repo = FakeAuthRepo();
    await _pump(tester, repo);
    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();
    await _fill(tester);
    await _submit(tester);
    expect(repo.signUps, ['me@example.com']);
    expect(find.byType(AppShell), findsOneWidget);
  });

  testWidgets('create account needing confirmation shows the email state', (
    tester,
  ) async {
    final repo = FakeAuthRepo(signUpResult: SignUpResult.confirmEmail);
    await _pump(tester, repo);
    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();
    await _fill(tester);
    await _submit(tester);
    expect(find.text('Check your email'), findsOneWidget);
    expect(find.textContaining('me@example.com'), findsOneWidget);
    expect(find.byType(AppShell), findsNothing);
    expect(_container(tester).read(onboardedProvider), isFalse);
    await tester.tap(find.text('Back to sign in'));
    await tester.pumpAndSettle();
    expect(find.byKey(LoginScreen.emailKey), findsOneWidget);
    expect(find.byKey(LoginScreen.forgotKey), findsOneWidget);
  });

  group('forgot password', () {
    testWidgets('needs an email first', (tester) async {
      final repo = FakeAuthRepo();
      await _pump(tester, repo);
      await tester.tap(find.byKey(LoginScreen.forgotKey));
      await tester.pumpAndSettle();
      expect(find.text('Enter your email.'), findsOneWidget);
      expect(find.text('Enter your password.'), findsNothing);
      expect(repo.resets, isEmpty);
    });

    testWidgets('sends the link and confirms', (tester) async {
      final repo = FakeAuthRepo();
      await _pump(tester, repo);
      await tester.enterText(
        find.byKey(LoginScreen.emailKey),
        'me@example.com',
      );
      await tester.tap(find.byKey(LoginScreen.forgotKey));
      await tester.pumpAndSettle();
      expect(repo.resets, ['me@example.com']);
      expect(find.textContaining('a reset link is on its way'), findsOneWidget);
      expect(find.byType(LoginScreen), findsOneWidget);
    });

    testWidgets('shows a failure plainly', (tester) async {
      final repo = FakeAuthRepo(failure: AuthFailure.tooManyTries);
      await _pump(tester, repo);
      await tester.enterText(
        find.byKey(LoginScreen.emailKey),
        'me@example.com',
      );
      await tester.tap(find.byKey(LoginScreen.forgotKey));
      await tester.pumpAndSettle();
      expect(find.text(AuthFailure.tooManyTries.message), findsOneWidget);
    });
  });

  testWidgets('guest path: persists the flag, goes to /scan, never signs in', (
    tester,
  ) async {
    final repo = FakeAuthRepo();
    await _pump(tester, repo);
    await tester.tap(find.byKey(LoginScreen.guestKey));
    await tester.pumpAndSettle();
    expect(find.byType(AppShell), findsOneWidget);
    expect(repo.signIns, isEmpty);
    final c = _container(tester);
    expect(c.read(onboardedProvider), isTrue);
    expect(c.read(routerProvider).canPop(), isFalse);
  });

  testWidgets('accounts not configured: calm note, guest only', (tester) async {
    await _pump(tester, const OfflineAuthRepo());
    expect(
      find.textContaining('Accounts are not set up in this build'),
      findsOneWidget,
    );
    expect(find.byKey(LoginScreen.emailKey), findsNothing);
    expect(find.byKey(LoginScreen.submitKey), findsNothing);
    await tester.tap(find.text('Continue as guest'));
    await tester.pumpAndSettle();
    expect(find.byType(AppShell), findsOneWidget);
  });

  testWidgets('from settings: guest opens login, success returns to Settings', (
    tester,
  ) async {
    final repo = FakeAuthRepo();
    await _pump(tester, repo, start: '/scan', chosen: true);
    final router = _container(tester).read(routerProvider);
    unawaited(router.push('/settings'));
    await tester.pumpAndSettle();
    expect(find.text('You are using Second Look as a guest'), findsOneWidget);
    await tester.tap(find.text('Sign in or create account'));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(PebbleBackButton), findsOneWidget);
    await _fill(tester);
    await _submit(tester);
    expect(find.byType(LoginScreen), findsNothing);
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('me@example.com'), findsOneWidget);
    expect(find.text('Signed in'), findsOneWidget);
  });

  testWidgets('from settings: continue as guest pops back', (tester) async {
    await _pump(tester, FakeAuthRepo(), start: '/scan', chosen: true);
    final router = _container(tester).read(routerProvider);
    unawaited(router.push('/settings'));
    await tester.pumpAndSettle();
    unawaited(router.push('/login?from=settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(LoginScreen.guestKey));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
  });

  group('no overflow on a small phone with big text and the keyboard', () {
    Future<void> small(WidgetTester tester, AuthRepo repo) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepoProvider.overrideWithValue(repo)],
          child: MaterialApp(
            theme: ThemeData(fontFamily: 'Nunito'),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.3)),
              child: child!,
            ),
            home: const LoginScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('sign in with an error shown', (tester) async {
      final repo = FakeAuthRepo(failure: AuthFailure.wrongCredentials);
      await small(tester, repo);
      await _fill(tester);
      await tester.ensureVisible(find.byKey(LoginScreen.submitKey));
      await tester.tap(find.byKey(LoginScreen.submitKey));
      await tester.pumpAndSettle();
      expect(find.text(AuthFailure.wrongCredentials.message), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('create account with validation errors', (tester) async {
      await small(tester, FakeAuthRepo());
      await tester.ensureVisible(find.text('Create account'));
      await tester.ensureVisible(find.text('Create account'));
      await tester.tap(find.text('Create account'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(LoginScreen.submitKey));
      await tester.tap(find.byKey(LoginScreen.submitKey));
      await tester.pumpAndSettle();
      expect(find.text('Enter your email.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('confirm-your-email state', (tester) async {
      await small(
        tester,
        FakeAuthRepo(signUpResult: SignUpResult.confirmEmail),
      );
      await tester.ensureVisible(find.text('Create account'));
      await tester.tap(find.text('Create account'));
      await tester.pumpAndSettle();
      await _fill(
        tester,
        email: 'a.very.long.email.address@subdomain.example.com',
      );
      await tester.ensureVisible(find.byKey(LoginScreen.submitKey));
      await tester.tap(find.byKey(LoginScreen.submitKey));
      await tester.pumpAndSettle();
      expect(find.text('Check your email'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('accounts not configured', (tester) async {
      await small(tester, const OfflineAuthRepo());
      expect(tester.takeException(), isNull);
    });
  });
}
