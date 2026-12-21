import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/auth_repo.dart';
import '../../providers.dart';
import '../../theme/tokens.dart';
import '../../widgets/widgets.dart';

const _body = TextStyle(
  fontFamily: Tokens.fontFamily,
  fontWeight: FontWeight.w700,
  fontSize: 15,
  height: 1.45,
  color: Tokens.muted,
);

enum _Mode { signIn, signUp }

/// Sign in, create an account, or continue as a guest. Guests are first-class:
/// the app works fully without an account.
///
/// [fromSettings] means a guest opened this from Settings: it was pushed, so
/// finishing (or choosing guest) pops back instead of going to the Scan tab.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key, this.fromSettings = false});

  final bool fromSettings;

  static const Key emailKey = ValueKey('login-email');
  static const Key passwordKey = ValueKey('login-password');
  static const Key submitKey = ValueKey('login-submit');
  static const Key guestKey = ValueKey('login-guest');
  static const Key forgotKey = ValueKey('login-forgot');
  static const Key showPasswordKey = ValueKey('login-show-password');

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();

  _Mode _mode = _Mode.signIn;
  bool _showPassword = false;
  bool _emailChecked = false;
  bool _passwordChecked = false;
  bool _busy = false;
  String? _error;
  String? _info;
  String? _confirmEmail;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  bool get _signUp => _mode == _Mode.signUp;

  String? get _emailError => _emailChecked ? validateEmail(_email.text) : null;
  String? get _passwordError => _passwordChecked
      ? validatePassword(_password.text, forSignUp: _signUp)
      : null;

  void _setMode(_Mode m) {
    if (m == _mode || _busy) return;
    setState(() {
      _mode = m;
      _error = null;
      _info = null;
      _emailChecked = false;
      _passwordChecked = false;
    });
  }

  void _edited() {
    if (_error == null && _info == null && !_emailChecked) return;
    setState(() {
      _error = null;
      _info = null;
    });
  }

  String _messageFor(Object e) => e is AuthUnavailable
      ? 'Accounts are not available in this build. You can still use Second '
            'Look as a guest.'
      : mapAuthError(e).message;

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _emailChecked = true;
      _passwordChecked = true;
      _error = null;
      _info = null;
    });
    if (_emailError != null || _passwordError != null) return;
    final repo = ref.read(authRepoProvider);
    final email = _email.text.trim();
    setState(() => _busy = true);
    try {
      if (_signUp) {
        final result = await repo.signUp(email, _password.text);
        if (!mounted) return;
        if (result == SignUpResult.confirmEmail) {
          setState(() {
            _busy = false;
            _confirmEmail = email;
            _password.clear();
          });
          return;
        }
      } else {
        await repo.signIn(email, _password.text);
        if (!mounted) return;
      }
      TextInput.finishAutofillContext();
      _finish();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _messageFor(e);
      });
    }
  }

  Future<void> _forgot() async {
    if (_busy) return;
    final problem = validateEmail(_email.text);
    if (problem != null) {
      setState(() {
        _emailChecked = true;
        _error = null;
        _info = null;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      await ref.read(authRepoProvider).resetPassword(_email.text.trim());
      if (!mounted) return;
      setState(() {
        _busy = false;
        _info =
            'If there is an account for that email, a reset link is on its '
            'way. Check your inbox.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _messageFor(e);
      });
    }
  }

  /// Signed in or chose guest: remember it and leave this screen for good.
  void _finish() {
    unawaited(ref.read(onboardedProvider.notifier).markChosen());
    if (widget.fromSettings && context.canPop()) {
      context.pop();
    } else {
      context.go('/scan');
    }
  }

  @override
  Widget build(BuildContext context) {
    final available = ref.watch(authRepoProvider).available;
    return PebbleScaffold(
      showBack: widget.fromSettings,
      padding: const EdgeInsets.fromLTRB(
        Tokens.pagePad,
        12,
        Tokens.pagePad,
        28,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: _confirmEmail != null ? _confirmView() : _formView(available),
        ),
      ),
    );
  }

  Widget _lockup() => const Padding(
    padding: EdgeInsets.only(top: 12, bottom: 22),
    child: BrandLockup(
      markSize: 72,
      axis: Axis.vertical,
      tagline: 'Give things a second look.',
    ),
  );

  Widget _guestLink() => Center(
    child: TextButton(
      key: LoginScreen.guestKey,
      onPressed: _busy ? null : _finish,
      style: TextButton.styleFrom(
        minimumSize: const Size(Tokens.minTap, Tokens.minTap),
        foregroundColor: Tokens.giveInk,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        textStyle: const TextStyle(
          fontFamily: Tokens.fontFamily,
          fontWeight: FontWeight.w900,
          fontSize: 16,
        ),
      ),
      child: const Text('Continue as guest'),
    ),
  );

  Widget _privacy() => const Padding(
    padding: EdgeInsets.only(top: 6),
    child: Text(
      'No account needed. Guests keep everything on their phone.',
      textAlign: TextAlign.center,
      style: _body,
    ),
  );

  Widget _formView(bool available) {
    if (!available) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _lockup(),
          const PebbleNotice(
            emoji: '🔒',
            tint: Tokens.giveTint,
            ink: Tokens.giveInk,
            text:
                'Accounts are not set up in this build, so everything stays '
                'on your phone. Second Look works fully as a guest.',
          ),
          const SizedBox(height: 18),
          PebbleButton(
            label: 'Continue as guest',
            color: Tokens.give,
            onPressed: _finish,
          ),
          _privacy(),
        ],
      );
    }
    return AutofillGroup(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _lockup(),
          PebbleSegmented<_Mode>(
            value: _mode,
            onChanged: _setMode,
            options: const [
              PebbleOption(value: _Mode.signIn, label: 'Sign in'),
              PebbleOption(value: _Mode.signUp, label: 'Create account'),
            ],
          ),
          const SizedBox(height: 16),
          PebbleCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: LoginScreen.emailKey,
                  controller: _email,
                  enabled: !_busy,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.email],
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: (_) => _edited(),
                  onSubmitted: (_) => _passwordFocus.requestFocus(),
                  style: _fieldStyle,
                  decoration: _decoration(
                    'Email',
                    error: _emailError,
                    icon: Icons.mail_outline_rounded,
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  key: LoginScreen.passwordKey,
                  controller: _password,
                  focusNode: _passwordFocus,
                  enabled: !_busy,
                  obscureText: !_showPassword,
                  keyboardType: TextInputType.visiblePassword,
                  textInputAction: TextInputAction.done,
                  autofillHints: [
                    _signUp
                        ? AutofillHints.newPassword
                        : AutofillHints.password,
                  ],
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: (_) => _edited(),
                  onSubmitted: (_) => _submit(),
                  style: _fieldStyle,
                  decoration: _decoration(
                    'Password',
                    error: _passwordError,
                    helper: _signUp
                        ? 'At least $kMinPasswordLength characters.'
                        : null,
                    icon: Icons.lock_outline_rounded,
                    suffix: IconButton(
                      key: LoginScreen.showPasswordKey,
                      tooltip: _showPassword
                          ? 'Hide password'
                          : 'Show password',
                      constraints: const BoxConstraints(
                        minWidth: Tokens.minTap,
                        minHeight: Tokens.minTap,
                      ),
                      onPressed: () =>
                          setState(() => _showPassword = !_showPassword),
                      icon: Icon(
                        _showPassword
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        color: Tokens.muted,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 14),
            Semantics(
              liveRegion: true,
              child: PebbleNotice.error(text: _error!),
            ),
          ],
          if (_info != null) ...[
            const SizedBox(height: 14),
            Semantics(
              liveRegion: true,
              child: PebbleNotice(
                emoji: '📬',
                tint: Tokens.useTint,
                ink: Tokens.useInk,
                text: _info!,
              ),
            ),
          ],
          const SizedBox(height: 18),
          PebbleButton(
            key: LoginScreen.submitKey,
            label: _signUp ? 'Create account' : 'Sign in',
            color: Tokens.give,
            loading: _busy,
            onPressed: _busy ? null : _submit,
          ),
          if (!_signUp)
            Center(
              child: TextButton(
                key: LoginScreen.forgotKey,
                onPressed: _busy ? null : _forgot,
                style: TextButton.styleFrom(
                  minimumSize: const Size(Tokens.minTap, Tokens.minTap),
                  foregroundColor: Tokens.muted,
                  textStyle: const TextStyle(
                    fontFamily: Tokens.fontFamily,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                child: const Text('Forgot password?'),
              ),
            ),
          const SizedBox(height: 4),
          _guestLink(),
          _privacy(),
        ],
      ),
    );
  }

  Widget _confirmView() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        const Center(
          child: Medallion(
            emoji: '📬',
            size: 96,
            tint: Tokens.useTint,
            shadowColor: Tokens.use,
          ),
        ),
        const SizedBox(height: 22),
        Semantics(
          header: true,
          child: const Text(
            'Check your email',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: Tokens.fontFamily,
              fontWeight: FontWeight.w900,
              fontSize: 28,
              height: 1.15,
              color: Tokens.ink,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'We sent a link to $_confirmEmail. Open it to confirm your '
          'account, then come back and sign in.',
          textAlign: TextAlign.center,
          style: _body,
        ),
        const SizedBox(height: 24),
        PebbleButton(
          label: 'Back to sign in',
          color: Tokens.give,
          onPressed: () => setState(() {
            _confirmEmail = null;
            _mode = _Mode.signIn;
            _emailChecked = false;
            _passwordChecked = false;
          }),
        ),
        const SizedBox(height: 4),
        _guestLink(),
      ],
    );
  }
}

const _fieldStyle = TextStyle(
  fontFamily: Tokens.fontFamily,
  fontWeight: FontWeight.w800,
  fontSize: 17,
  color: Tokens.ink,
);

InputDecoration _decoration(
  String label, {
  String? error,
  String? helper,
  IconData? icon,
  Widget? suffix,
}) {
  OutlineInputBorder border(Color c, [double w = 0]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(18),
    borderSide: w == 0 ? BorderSide.none : BorderSide(color: c, width: w),
  );
  return InputDecoration(
    labelText: label,
    errorText: error,
    errorMaxLines: 3,
    helperText: helper,
    helperMaxLines: 2,
    filled: true,
    fillColor: Tokens.bg,
    prefixIcon: icon == null ? null : Icon(icon, color: Tokens.muted),
    suffixIcon: suffix,
    labelStyle: const TextStyle(
      fontFamily: Tokens.fontFamily,
      fontWeight: FontWeight.w700,
      color: Tokens.muted,
    ),
    helperStyle: _body.copyWith(fontSize: 13),
    errorStyle: const TextStyle(
      fontFamily: Tokens.fontFamily,
      fontWeight: FontWeight.w800,
      fontSize: 13,
      color: Tokens.error,
    ),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    border: border(Tokens.bg),
    enabledBorder: border(Tokens.bg),
    disabledBorder: border(Tokens.bg),
    focusedBorder: border(Tokens.give, 2),
    errorBorder: border(Tokens.error, 2),
    focusedErrorBorder: border(Tokens.error, 2),
  );
}
