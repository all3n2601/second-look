import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:second_look/data/auth_repo.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

class _MockAuth extends Mock implements sb.GoTrueClient {}

sb.User _user({String email = 'a@b.co', List<sb.UserIdentity>? identities}) =>
    sb.User(
      id: 'u1',
      appMetadata: const {},
      userMetadata: const {},
      aud: 'authenticated',
      createdAt: '2026-01-01T00:00:00Z',
      email: email,
      identities: identities,
    );

sb.Session _session() =>
    sb.Session(accessToken: 'tok', tokenType: 'bearer', user: _user());

Future<AuthFailure> _failureOf(Future<void> Function() call) async {
  try {
    await call();
  } on AuthFailed catch (e) {
    return e.failure;
  }
  fail('expected AuthFailed');
}

void main() {
  group('validation', () {
    test('email', () {
      expect(validateEmail(''), 'Enter your email.');
      expect(validateEmail('   '), 'Enter your email.');
      expect(validateEmail('nope'), contains('does not look right'));
      expect(validateEmail('a@b'), contains('does not look right'));
      expect(validateEmail('a b@c.com'), contains('does not look right'));
      expect(validateEmail(' me@example.com '), isNull);
    });

    test('password', () {
      expect(validatePassword(''), 'Enter your password.');
      expect(validatePassword('1234567'), 'Use at least 8 characters.');
      expect(validatePassword('12345678'), isNull);
      // Signing in never second-guesses the length of an existing password.
      expect(validatePassword('abc', forSignUp: false), isNull);
    });
  });

  group('AuthFailure messages', () {
    test('every failure has a plain-language message', () {
      const expected = {
        AuthFailure.wrongCredentials: 'That email or password is not right.',
        AuthFailure.emailInUse: 'There is already an account with that email.',
        AuthFailure.weakPassword: 'at least 8 characters',
        AuthFailure.invalidEmail: 'That email does not look right.',
        AuthFailure.offline: 'No internet connection.',
        AuthFailure.tooManyTries: 'Too many tries.',
        AuthFailure.confirmEmailFirst: 'confirm your email first',
        AuthFailure.unknown: 'Something went wrong.',
      };
      expect(expected.keys.toSet(), AuthFailure.values.toSet());
      for (final e in expected.entries) {
        expect(e.key.message, contains(e.value), reason: e.key.name);
      }
    });
  });

  group('mapAuthError', () {
    AuthFailure api(String message, {String? code, String? status}) =>
        mapAuthError(
          sb.AuthApiException(message, code: code, statusCode: status),
        );

    test('maps Supabase auth errors', () {
      expect(
        api('Invalid login credentials', code: 'invalid_credentials'),
        AuthFailure.wrongCredentials,
      );
      expect(
        api('Email not confirmed', code: 'email_not_confirmed'),
        AuthFailure.confirmEmailFirst,
      );
      expect(
        api('User already registered', code: 'user_already_exists'),
        AuthFailure.emailInUse,
      );
      expect(api('User already registered'), AuthFailure.emailInUse);
      expect(
        api('Password should be at least 6 characters', code: 'weak_password'),
        AuthFailure.weakPassword,
      );
      expect(
        mapAuthError(
          sb.AuthWeakPasswordException(
            message: 'weak',
            statusCode: '422',
            reasons: const ['length'],
          ),
        ),
        AuthFailure.weakPassword,
      );
      expect(
        api('Too many', code: 'over_request_rate_limit', status: '429'),
        AuthFailure.tooManyTries,
      );
      expect(api('slow down', status: '429'), AuthFailure.tooManyTries);
      expect(
        api('Unable to validate email address: invalid format'),
        AuthFailure.invalidEmail,
      );
      expect(api('who knows', code: 'weird'), AuthFailure.unknown);
    });

    test('maps network errors to offline', () {
      expect(mapAuthError(const SocketException('x')), AuthFailure.offline);
      expect(mapAuthError(TimeoutException('x')), AuthFailure.offline);
      expect(
        mapAuthError(sb.AuthRetryableFetchException()),
        AuthFailure.offline,
      );
    });

    test('passes AuthFailed through and defaults to unknown', () {
      expect(
        mapAuthError(const AuthFailed(AuthFailure.emailInUse)),
        AuthFailure.emailInUse,
      );
      expect(mapAuthError(StateError('x')), AuthFailure.unknown);
    });
  });

  group('OfflineAuthRepo', () {
    const repo = OfflineAuthRepo();

    test('is unavailable and signed out', () {
      expect(repo.available, isFalse);
      expect(repo.currentUser, isNull);
    });

    test('network methods throw AuthUnavailable', () async {
      await expectLater(
        repo.signIn('a@b.co', 'password1'),
        throwsA(isA<AuthUnavailable>()),
      );
      await expectLater(
        repo.signUp('a@b.co', 'password1'),
        throwsA(isA<AuthUnavailable>()),
      );
      await expectLater(
        repo.resetPassword('a@b.co'),
        throwsA(isA<AuthUnavailable>()),
      );
      await repo.signOut();
    });
  });

  group('SupabaseAuthRepo', () {
    late _MockAuth auth;
    late SupabaseAuthRepo repo;

    setUp(() {
      auth = _MockAuth();
      repo = SupabaseAuthRepo(auth);
    });

    test('signIn trims the email and calls signInWithPassword', () async {
      when(
        () => auth.signInWithPassword(
          email: any(named: 'email'),
          password: any(named: 'password'),
        ),
      ).thenAnswer((_) async => sb.AuthResponse(session: _session()));
      await repo.signIn('  a@b.co ', 'password1');
      verify(
        () => auth.signInWithPassword(email: 'a@b.co', password: 'password1'),
      ).called(1);
    });

    test('signIn maps a wrong password', () async {
      when(
        () => auth.signInWithPassword(
          email: any(named: 'email'),
          password: any(named: 'password'),
        ),
      ).thenThrow(
        const sb.AuthApiException(
          'Invalid login credentials',
          code: 'invalid_credentials',
          statusCode: '400',
        ),
      );
      expect(
        await _failureOf(() => repo.signIn('a@b.co', 'password1')),
        AuthFailure.wrongCredentials,
      );
    });

    test('signIn maps a dead network', () async {
      when(
        () => auth.signInWithPassword(
          email: any(named: 'email'),
          password: any(named: 'password'),
        ),
      ).thenThrow(const SocketException('no route'));
      expect(
        await _failureOf(() => repo.signIn('a@b.co', 'password1')),
        AuthFailure.offline,
      );
    });

    test('invalid email never reaches the network', () async {
      expect(
        await _failureOf(() => repo.signIn('nope', 'password1')),
        AuthFailure.invalidEmail,
      );
      expect(
        await _failureOf(() => repo.resetPassword('nope')),
        AuthFailure.invalidEmail,
      );
      verifyNever(
        () => auth.signInWithPassword(
          email: any(named: 'email'),
          password: any(named: 'password'),
        ),
      );
    });

    test('signUp enforces the minimum password length client-side', () async {
      expect(
        await _failureOf(() => repo.signUp('a@b.co', '1234567')),
        AuthFailure.weakPassword,
      );
      verifyNever(
        () => auth.signUp(
          email: any(named: 'email'),
          password: any(named: 'password'),
        ),
      );
    });

    test('signUp with a session means signed in', () async {
      when(
        () => auth.signUp(
          email: any(named: 'email'),
          password: any(named: 'password'),
        ),
      ).thenAnswer(
        (_) async => sb.AuthResponse(session: _session(), user: _user()),
      );
      expect(await repo.signUp('a@b.co', 'password1'), SignUpResult.signedIn);
    });

    test('signUp without a session asks to confirm the email', () async {
      when(
        () => auth.signUp(
          email: any(named: 'email'),
          password: any(named: 'password'),
        ),
      ).thenAnswer(
        (_) async => sb.AuthResponse(
          user: _user(
            identities: [
              sb.UserIdentity(
                id: 'i',
                userId: 'u1',
                identityData: const {},
                identityId: 'i',
                provider: 'email',
                createdAt: '2026-01-01T00:00:00Z',
                lastSignInAt: '2026-01-01T00:00:00Z',
              ),
            ],
          ),
        ),
      );
      expect(
        await repo.signUp('a@b.co', 'password1'),
        SignUpResult.confirmEmail,
      );
    });

    test(
      'signUp for an existing email (no identities) is emailInUse',
      () async {
        when(
          () => auth.signUp(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenAnswer(
          (_) async => sb.AuthResponse(user: _user(identities: const [])),
        );
        expect(
          await _failureOf(() => repo.signUp('a@b.co', 'password1')),
          AuthFailure.emailInUse,
        );
      },
    );

    test('resetPassword calls Supabase with the trimmed email', () async {
      when(() => auth.resetPasswordForEmail(any())).thenAnswer((_) async {});
      await repo.resetPassword(' a@b.co ');
      verify(() => auth.resetPasswordForEmail('a@b.co')).called(1);
    });

    test('currentUser exposes only id and email', () {
      when(() => auth.currentUser).thenReturn(_user(email: 'me@x.io'));
      expect(repo.currentUser, const AuthUser(id: 'u1', email: 'me@x.io'));
      when(() => auth.currentUser).thenReturn(null);
      expect(repo.currentUser, isNull);
    });
  });
}
