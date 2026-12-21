import 'dart:async';

import 'package:flutter/material.dart';

import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/brand_mark.dart';

/// Total length of the intro animation.
const Duration kSplashDuration = Duration(milliseconds: 1600);

/// How long the final frame stays up when motion is reduced.
const Duration kSplashReducedHold = Duration(milliseconds: 400);

const String kSplashTagline = 'Use it. Give it. Toss it right.';

/// Branded intro: the logo settles in with a soft ring pulse, then the
/// wordmark and tagline fade up. Matches the native launch screen's ground
/// colour so there is no visible jump. Never waits on the network.
///
/// [onFinished] is called exactly once: when the animation ends, when the user
/// taps to skip, or 400 ms after showing the final frame if motion is
/// reduced. It is never called after the widget is disposed.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.onFinished});

  final VoidCallback onFinished;

  @visibleForTesting
  static const Key tapKey = ValueKey('splash-tap');

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: kSplashDuration,
  );
  Timer? _hold;
  bool _started = false;
  bool _finished = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (motionReduced(context)) {
      _c.value = 1;
      _hold = Timer(kSplashReducedHold, _finish);
    } else {
      _c.addStatusListener((s) {
        if (s == AnimationStatus.completed) _finish();
      });
      _c.forward();
    }
  }

  void _finish() {
    if (_finished || !mounted) return;
    _finished = true;
    _hold?.cancel();
    widget.onFinished();
  }

  @override
  void dispose() {
    _hold?.cancel();
    _c.dispose();
    super.dispose();
  }

  Animation<double> _span(
    double from,
    double to, [
    Curve curve = Curves.easeOut,
  ]) => CurvedAnimation(
    parent: _c,
    curve: Interval(from, to, curve: curve),
  );

  @override
  Widget build(BuildContext context) {
    final markIn = _span(0.0, 0.45, Curves.easeOutBack);
    final markFade = _span(0.0, 0.28);
    final ring = _span(0.12, 0.8, Curves.easeOutCubic);
    final word = _span(0.34, 0.64, Curves.easeOutCubic);
    final tag = _span(0.48, 0.78, Curves.easeOutCubic);

    Widget fadeUp(Animation<double> a, Widget child) => AnimatedBuilder(
      animation: a,
      builder: (_, child) => Opacity(
        opacity: a.value.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(0, (1 - a.value) * 14),
          child: child,
        ),
      ),
      child: child,
    );

    const markSize = 112.0;
    return Semantics(
      container: true,
      label: 'Second Look. $kSplashTagline',
      child: GestureDetector(
        key: SplashScreen.tapKey,
        behavior: HitTestBehavior.opaque,
        onTap: _finish,
        child: ColoredBox(
          color: Tokens.bg,
          child: ExcludeSemantics(
            child: Center(
              child: SingleChildScrollView(
                physics: const NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(
                  horizontal: 28,
                  vertical: 24,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: markSize * 1.9,
                      height: markSize * 1.9,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          AnimatedBuilder(
                            animation: ring,
                            builder: (_, _) {
                              final t = ring.value;
                              return Opacity(
                                opacity: ((1 - t) * 0.9).clamp(0.0, 1.0),
                                child: Container(
                                  width: markSize * (0.9 + 0.9 * t),
                                  height: markSize * (0.9 + 0.9 * t),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: Tokens.give.withValues(
                                        alpha: 0.35,
                                      ),
                                      width: 3,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                          AnimatedBuilder(
                            animation: _c,
                            builder: (_, child) => Opacity(
                              opacity: markFade.value.clamp(0.0, 1.0),
                              child: Transform.scale(
                                scale: 0.78 + 0.22 * markIn.value,
                                child: child,
                              ),
                            ),
                            child: const BrandMark(size: markSize),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    fadeUp(
                      word,
                      const Text(
                        'Second Look',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: Tokens.fontFamily,
                          fontWeight: FontWeight.w900,
                          fontSize: 36,
                          height: 1.1,
                          color: Tokens.ink,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    fadeUp(
                      tag,
                      const Text(
                        kSplashTagline,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: Tokens.fontFamily,
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                          height: 1.35,
                          color: Tokens.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
