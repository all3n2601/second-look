import 'dart:async';

import 'package:second_look/data/auth_repo.dart';

/// Scriptable [AuthRepo] for widget tests. Records calls (never real
/// credentials) and can fail on demand.
class FakeAuthRepo implements AuthRepo {
  FakeAuthRepo({
    this.available = true,
    AuthUser? user,
    this.failure,
    this.signUpResult = SignUpResult.signedIn,
    this.hold,
    // ignore: prefer_initializing_formals
  }) : _user = user;

  @override
  final bool available;

  /// Thrown (as [AuthFailed]) by signIn / signUp / resetPassword when set.
  AuthFailure? failure;
  SignUpResult signUpResult;

  /// When set, network calls wait for it (to observe the loading state).
  Completer<void>? hold;

  AuthUser? _user;
  final _changes = StreamController<AuthUser?>.broadcast();

  final List<String> signIns = [];
  final List<String> signUps = [];
  final List<String> resets = [];
  int signOuts = 0;

  @override
  AuthUser? get currentUser => _user;

  @override
  Stream<AuthUser?> get userChanges => _changes.stream;

  Future<void> _gate() async {
    final h = hold;
    if (h != null) await h.future;
    final f = failure;
    if (f != null) throw AuthFailed(f);
  }

  void _set(AuthUser? u) {
    _user = u;
    _changes.add(u);
  }

  @override
  Future<void> signIn(String email, String password) async {
    signIns.add(email);
    await _gate();
    _set(AuthUser(id: 'u1', email: email));
  }

  @override
  Future<SignUpResult> signUp(String email, String password) async {
    signUps.add(email);
    await _gate();
    if (signUpResult == SignUpResult.signedIn) {
      _set(AuthUser(id: 'u1', email: email));
    }
    return signUpResult;
  }

  @override
  Future<void> signOut() async {
    signOuts++;
    _set(null);
  }

  @override
  Future<void> resetPassword(String email) async {
    resets.add(email);
    await _gate();
  }
}
