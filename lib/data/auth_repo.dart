import 'dart:async';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart' as sb;

/// Accounts are optional: guests keep everything on their phone. Signed-in
/// users get a Supabase Auth account (email + password). Passwords are never
/// stored by the app, and neither credentials nor tokens are ever logged.

/// Shortest password the app accepts (also enforced client-side).
const int kMinPasswordLength = 8;

/// The signed-in person. Deliberately tiny: no tokens leave the repo.
class AuthUser {
  const AuthUser({required this.id, this.email});

  final String id;
  final String? email;

  @override
  bool operator ==(Object other) =>
      other is AuthUser && other.id == id && other.email == email;

  @override
  int get hashCode => Object.hash(id, email);
}

/// What went wrong, in terms the UI can explain.
enum AuthFailure {
  wrongCredentials,
  emailInUse,
  weakPassword,
  invalidEmail,
  offline,
  tooManyTries,
  confirmEmailFirst,
  unknown;

  /// Plain-language message shown to the person.
  String get message => switch (this) {
    AuthFailure.wrongCredentials =>
      'That email or password is not right. Check them and try again.',
    AuthFailure.emailInUse =>
      'There is already an account with that email. Try signing in instead.',
    AuthFailure.weakPassword =>
      'Choose a password with at least $kMinPasswordLength characters.',
    AuthFailure.invalidEmail =>
      'That email does not look right. Check it for typos.',
    AuthFailure.offline =>
      'No internet connection. Check your connection and try again.',
    AuthFailure.tooManyTries =>
      'Too many tries. Wait a minute, then try again.',
    AuthFailure.confirmEmailFirst =>
      'Please confirm your email first. We sent you a link.',
    AuthFailure.unknown => 'Something went wrong. Please try again.',
  };
}

/// Thrown by [AuthRepo] network methods for any expected failure.
class AuthFailed implements Exception {
  const AuthFailed(this.failure);

  final AuthFailure failure;

  @override
  String toString() => 'AuthFailed(${failure.name})';
}

/// Thrown by [OfflineAuthRepo]: this build has no Supabase configuration, so
/// accounts do not exist. The app still works fully as a guest.
class AuthUnavailable implements Exception {
  const AuthUnavailable();

  @override
  String toString() => 'AuthUnavailable';
}

enum SignUpResult {
  /// An account exists and a session started.
  signedIn,

  /// An account was created; the person must confirm their email first.
  confirmEmail,
}

/// Plain-words validation, shared by the form and the repo. Null means fine.
String? validateEmail(String raw) {
  final email = raw.trim();
  if (email.isEmpty) return 'Enter your email.';
  if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$').hasMatch(email)) {
    return 'That email does not look right. Check it for typos.';
  }
  return null;
}

String? validatePassword(String password, {bool forSignUp = true}) {
  if (password.isEmpty) return 'Enter your password.';
  if (forSignUp && password.length < kMinPasswordLength) {
    return 'Use at least $kMinPasswordLength characters.';
  }
  return null;
}

abstract class AuthRepo {
  /// False when this build has no accounts backend (offline configuration).
  bool get available;

  AuthUser? get currentUser;

  /// Emits whenever the signed-in person changes (null = signed out).
  Stream<AuthUser?> get userChanges;

  /// Throws [AuthFailed] or [AuthUnavailable].
  Future<void> signIn(String email, String password);

  /// Throws [AuthFailed] or [AuthUnavailable].
  Future<SignUpResult> signUp(String email, String password);

  Future<void> signOut();

  /// Sends a reset link. Throws [AuthFailed] or [AuthUnavailable].
  Future<void> resetPassword(String email);
}

/// Used when Supabase is not configured. Network methods throw
/// [AuthUnavailable]; there is never a signed-in user.
class OfflineAuthRepo implements AuthRepo {
  const OfflineAuthRepo();

  @override
  bool get available => false;

  @override
  AuthUser? get currentUser => null;

  @override
  Stream<AuthUser?> get userChanges => const Stream.empty();

  @override
  Future<void> signIn(String email, String password) =>
      Future.error(const AuthUnavailable());

  @override
  Future<SignUpResult> signUp(String email, String password) =>
      Future.error(const AuthUnavailable());

  @override
  Future<void> signOut() async {}

  @override
  Future<void> resetPassword(String email) =>
      Future.error(const AuthUnavailable());
}

/// Maps any error from the auth client (or the network) to an [AuthFailure].
/// Never includes the error text anywhere it could be logged.
AuthFailure mapAuthError(Object error) {
  if (error is AuthFailed) return error.failure;
  if (error is SocketException ||
      error is TimeoutException ||
      error is sb.AuthRetryableFetchException) {
    return AuthFailure.offline;
  }
  if (error is sb.AuthException) {
    final code = error.code;
    final status = error.statusCode;
    final msg = error.message.toLowerCase();
    if (code == 'invalid_credentials' || msg.contains('invalid login')) {
      return AuthFailure.wrongCredentials;
    }
    if (code == 'email_not_confirmed' || msg.contains('not confirmed')) {
      return AuthFailure.confirmEmailFirst;
    }
    if (code == 'user_already_exists' ||
        code == 'email_exists' ||
        msg.contains('already registered')) {
      return AuthFailure.emailInUse;
    }
    if (error is sb.AuthWeakPasswordException ||
        code == 'weak_password' ||
        msg.contains('password should be')) {
      return AuthFailure.weakPassword;
    }
    if (code == 'over_request_rate_limit' ||
        code == 'over_email_send_rate_limit' ||
        status == '429') {
      return AuthFailure.tooManyTries;
    }
    if (code == 'email_address_invalid' ||
        code == 'validation_failed' ||
        msg.contains('invalid format') ||
        msg.contains('valid email')) {
      return AuthFailure.invalidEmail;
    }
    return AuthFailure.unknown;
  }
  // package:http's ClientException (no connection, DNS failure).
  final name = error.runtimeType.toString();
  if (name == 'ClientException' || name == '_ClientSocketException') {
    return AuthFailure.offline;
  }
  return AuthFailure.unknown;
}

/// [AuthRepo] over Supabase Auth. [client] is a seam for tests.
class SupabaseAuthRepo implements AuthRepo {
  SupabaseAuthRepo(this._client);

  /// Null when Supabase is not initialised (no config, or init failed).
  static SupabaseAuthRepo? tryCreate() {
    try {
      final supabase = sb.Supabase.instance;
      if (!supabase.isInitialized) return null;
      return SupabaseAuthRepo(supabase.client.auth);
    } catch (_) {
      return null;
    }
  }

  final sb.GoTrueClient _client;

  @override
  bool get available => true;

  AuthUser? _map(sb.User? u) => u == null
      ? null
      : AuthUser(
          id: u.id,
          email: (u.email == null || u.email!.isEmpty) ? null : u.email,
        );

  @override
  AuthUser? get currentUser => _map(_client.currentUser);

  @override
  Stream<AuthUser?> get userChanges =>
      _client.onAuthStateChange.map((s) => _map(s.session?.user));

  @override
  Future<void> signIn(String email, String password) async {
    final e = email.trim();
    if (validateEmail(e) != null) {
      throw const AuthFailed(AuthFailure.invalidEmail);
    }
    try {
      await _client.signInWithPassword(email: e, password: password);
    } catch (err) {
      throw AuthFailed(mapAuthError(err));
    }
  }

  @override
  Future<SignUpResult> signUp(String email, String password) async {
    final e = email.trim();
    if (validateEmail(e) != null) {
      throw const AuthFailed(AuthFailure.invalidEmail);
    }
    if (password.length < kMinPasswordLength) {
      throw const AuthFailed(AuthFailure.weakPassword);
    }
    try {
      final res = await _client.signUp(email: e, password: password);
      // With email confirmation on, Supabase hides "already registered" by
      // returning a user with no identities and no session.
      final identities = res.user?.identities;
      if (res.session == null && identities != null && identities.isEmpty) {
        throw const AuthFailed(AuthFailure.emailInUse);
      }
      return res.session != null
          ? SignUpResult.signedIn
          : SignUpResult.confirmEmail;
    } on AuthFailed {
      rethrow;
    } catch (err) {
      throw AuthFailed(mapAuthError(err));
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _client.signOut();
    } catch (_) {
      // Offline sign-out still clears the local session on the client.
      await _client.signOut(scope: sb.SignOutScope.local).catchError((_) {});
    }
  }

  @override
  Future<void> resetPassword(String email) async {
    final e = email.trim();
    if (validateEmail(e) != null) {
      throw const AuthFailed(AuthFailure.invalidEmail);
    }
    try {
      await _client.resetPasswordForEmail(e);
    } catch (err) {
      throw AuthFailed(mapAuthError(err));
    }
  }
}

/// The repo for this run: Supabase when it is configured, else offline.
AuthRepo createAuthRepo() =>
    SupabaseAuthRepo.tryCreate() ?? const OfflineAuthRepo();
