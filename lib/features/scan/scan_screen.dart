import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';

import '../../core/decision_engine.dart';
import '../../core/haptics.dart';
import '../../core/models.dart';
import '../../data/scan_api.dart';
import '../../providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/widgets.dart';
import '../result/result_args.dart';
import '../shared/kind_icon.dart';
import 'camera_gateway.dart';

/// Last scans, newest first. Errors read as an empty list: the strip is a
/// convenience and must never break the screen.
final recentScansProvider = FutureProvider.autoDispose<List<ScanResult>>((
  ref,
) async {
  try {
    return await ref.watch(scanCacheProvider).recent(limit: 10);
  } catch (_) {
    return const [];
  }
});

/// [released] means we gave the camera back on purpose (app backgrounded, or
/// another tab/route is on top) and will restart it on return.
enum _CameraStatus { starting, ready, denied, released }

class ScanScreen extends ConsumerStatefulWidget {
  const ScanScreen({super.key});

  @visibleForTesting
  static const Key shutterKey = ValueKey('shutter');
  @visibleForTesting
  static const Key progressKey = ValueKey('identify-progress');
  @visibleForTesting
  static const Key pickFromListKey = ValueKey('pick-from-list');
  @visibleForTesting
  static const Key aiOffKey = ValueKey('scan-ai-off');
  @visibleForTesting
  static const Key aiOffSettingsKey = ValueKey('scan-ai-off-settings');
  @visibleForTesting
  static const Key brandKey = ValueKey('scan-brand');
  @visibleForTesting
  static const Key recentStripKey = ValueKey('recent-strip');

  @override
  ConsumerState<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends ConsumerState<ScanScreen>
    with WidgetsBindingObserver {
  late final CameraGateway _camera;
  _CameraStatus _status = _CameraStatus.starting;
  int _initGeneration = 0;
  bool _identifying = false;
  Uint8List? _frozenFrame;

  /// Bumped whenever a scan attempt starts or is abandoned, so a late result
  /// from an abandoned attempt is dropped instead of pushing a stale /result.
  int _attempt = 0;

  /// The /result route of the current attempt is (or was just) on top. The
  /// frozen frame and progress stay up under it; they are cleared when Scan
  /// is the visible destination again, by any path (pop, `go('/scan')`, a tab
  /// switch back). Never by awaiting the push: `go()` drops pushed routes
  /// without completing their future.
  bool _resultPushed = false;

  // The camera runs only while the app is in the foreground and this screen
  // is the visible destination (its tab is selected and no route is pushed on
  // top). The indexed stack keeps the screen mounted in every other case.
  bool _foreground = true;
  bool _visible = true;
  bool _wantCamera = true;
  GoRouter? _router;

  /// Settings > "Identify items with AI". Off means the camera never starts
  /// and no photo is taken or sent anywhere.
  bool _aiOn = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _camera = ref.read(cameraGatewayProvider);
    _aiOn = ref.read(settingsProvider).identifyWithAi;
    if (_aiOn) {
      _startCamera();
    } else {
      _wantCamera = false;
      _status = _CameraStatus.released;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final router = GoRouter.maybeOf(context);
    if (!identical(router, _router)) {
      _router?.routerDelegate.removeListener(_onRouteChanged);
      _router = router;
      router?.routerDelegate.addListener(_onRouteChanged);
      _onRouteChanged();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _router?.routerDelegate.removeListener(_onRouteChanged);
    _initGeneration++;
    _camera.dispose();
    super.dispose();
  }

  void _onRouteChanged() {
    final router = _router;
    if (router == null || !mounted) return;
    // `.last` is the top-most match, including routes pushed on top
    // (`uri` keeps the location that was last navigated to with go()).
    final matches = router.routerDelegate.currentConfiguration;
    final visible =
        matches.isNotEmpty && matches.last.matchedLocation == '/scan';
    if (visible == _visible) return;
    _visible = visible;
    // Back on Scan after the result route was left (popped, replaced by
    // go('/scan'), or the tab was re-selected): clear the old scan. An
    // identify still in flight on a visible Scan is left alone.
    if (visible && _resultPushed) _resetScan();
    _syncCamera();
  }

  /// Abandons the current attempt and clears the identifying overlay.
  void _resetScan() {
    _attempt++;
    _resultPushed = false;
    if (_identifying || _frozenFrame != null) {
      setState(() {
        _identifying = false;
        _frozenFrame = null;
      });
    }
    // Refresh the recent strip once the current frame is done.
    scheduleMicrotask(() {
      if (mounted) ref.invalidate(recentScansProvider);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Only `paused`: iOS shows its permission prompt as `inactive`, which
    // must not tear down a camera that is still starting.
    if (state == AppLifecycleState.paused) {
      _foreground = false;
    } else if (state == AppLifecycleState.resumed) {
      _foreground = true;
    } else {
      return;
    }
    _syncCamera();
  }

  /// Starts or releases the camera when "should it run" changes.
  void _syncCamera() {
    final want = _visible && _foreground && _aiOn;
    if (want == _wantCamera) return;
    _wantCamera = want;
    if (want) {
      switch (_status) {
        case _CameraStatus.released:
          _startCamera();
        // Retry quietly: the "Camera is off" page stays up until init
        // actually succeeds (also covers granting access in Settings).
        case _CameraStatus.denied:
          _startCamera(quiet: true);
        case _CameraStatus.starting || _CameraStatus.ready:
          break;
      }
    } else if (_status == _CameraStatus.ready ||
        (_status == _CameraStatus.starting && (!_visible || !_aiOn))) {
      // A start that is only interrupted by the app pausing is left alone:
      // on Android the permission prompt pauses the app mid-init.
      _releaseCamera();
    }
  }

  Future<void> _startCamera({bool quiet = false}) async {
    final generation = ++_initGeneration;
    if (!quiet && mounted) _setStatus(_CameraStatus.starting);
    final ok = await _camera.init();
    if (!mounted || generation != _initGeneration) return;
    if (ok && !_wantCamera) {
      // Finished after the camera stopped being wanted (hidden or app
      // paused while it was starting, including a quiet retry from denied).
      _releaseCamera();
      return;
    }
    _setStatus(ok ? _CameraStatus.ready : _CameraStatus.denied);
  }

  /// Gives the camera back. Not gated on a frame: when the app pauses,
  /// frames are disabled before lifecycle observers run, so a post-frame
  /// callback would not fire until resume. The gateway's `preview()` yields
  /// an empty box as soon as it is disposed and its teardown is queued
  /// asynchronously, so the preview is gone before the controller is.
  void _releaseCamera() {
    _initGeneration++;
    _setStatus(_CameraStatus.released);
    _camera.dispose();
  }

  void _setStatus(_CameraStatus status) {
    setState(() => _status = status);
  }

  void _onAiSettingChanged(bool on) {
    if (on == _aiOn) return;
    _aiOn = on;
    if (!on) {
      // Drop anything in flight: its result must not be shown.
      _attempt++;
      if (_identifying || _frozenFrame != null) {
        setState(() {
          _identifying = false;
          _frozenFrame = null;
        });
      }
    }
    _syncCamera();
    if (mounted) setState(() {});
  }

  Future<void> _onShutter() async {
    // Never capture or upload with AI scanning off, whatever the UI state.
    if (!ref.read(settingsProvider).identifyWithAi) return;
    if (_identifying || _status != _CameraStatus.ready) return;
    tapHaptic(ref);
    final attempt = ++_attempt;
    setState(() => _identifying = true);

    final Uint8List bytes;
    try {
      bytes = await _camera.capture();
    } catch (_) {
      if (!mounted || attempt != _attempt) return;
      setState(() => _identifying = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't take the photo. Try again.")),
      );
      return;
    }
    if (!mounted || attempt != _attempt) return;
    successHaptic(ref);
    setState(() => _frozenFrame = bytes);

    ScanOutcome outcome;
    ScanApi? api;
    try {
      api = await ref.read(scanApiProvider.future);
    } catch (_) {
      // Our own setup failed (e.g. the rule book did not load). Not the
      // user's connection, so do not report it as offline.
      api = null;
    }
    if (api == null) {
      outcome = const ScanOutcome.failed(ScanFailure.unrecognized);
    } else {
      try {
        outcome = await api.identify(bytes);
      } catch (_) {
        outcome = const ScanOutcome.failed(ScanFailure.offline);
      }
    }
    if (!mounted || attempt != _attempt) return;
    if (!_visible) {
      // The user left Scan (another tab, or a recent scan was opened) while
      // this was in flight: drop the result rather than push /result from
      // somewhere else, and leave a clean Scan screen behind.
      _resetScan();
      return;
    }

    final result = outcome.result;
    final args = result != null
        ? ResultArgs(scan: result, photo: bytes)
        : ResultArgs(failure: outcome.failure ?? ScanFailure.unrecognized);
    ref.invalidate(recentScansProvider);
    // The frozen frame and progress stay up under the route transition;
    // _onRouteChanged clears them when Scan is visible again. The push future
    // is deliberately not awaited: it never completes if the route is dropped
    // by go('/scan').
    _resultPushed = true;
    unawaited(context.push('/result', extra: args));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(
      settingsProvider.select((s) => s.identifyWithAi),
      (_, on) => _onAiSettingChanged(on),
    );
    if (!_aiOn) return const _AiOff();
    if (_status == _CameraStatus.denied) return const _CameraOff();

    final ready = _status == _CameraStatus.ready;
    return PebbleScaffold(
      scroll: false,
      padding: EdgeInsets.zero,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(Tokens.pagePad, 10, Tokens.pagePad, 0),
            child: _ScanHeader(
              subtitle: "Point at it. We'll tell you the best thing to do.",
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final scans = ref.watch(recentScansProvider).value;
                final hasRecent = !_identifying && (scans?.isNotEmpty ?? false);
                // Room left for the card once the link and the strip are placed.
                final below = _kLinkHeight + (hasRecent ? _kRecentHeight : 0);
                final bottomInset = MediaQuery.paddingOf(context).bottom;
                final stageHeight = math.max(
                  260.0,
                  constraints.maxHeight - below - bottomInset - 8,
                );
                return SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  padding: EdgeInsets.only(bottom: bottomInset + 8),
                  child: Column(
                    children: [
                      SizedBox(
                        height: stageHeight,
                        child: _Stage(
                          camera: ready ? _camera.preview() : null,
                          starting: _status == _CameraStatus.starting,
                          frame: _frozenFrame,
                          identifying: _identifying,
                          shutterEnabled: ready && !_identifying,
                          onShutter: _onShutter,
                        ),
                      ),
                      _PickFromListLink(
                        onTap: () {
                          tapHaptic(ref);
                          context.push('/result', extra: const ResultArgs());
                        },
                      ),
                      if (hasRecent) const _RecentStrip(),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Scan header: the logo with the wordmark and the gear on one row, then the
/// headline (the screen's semantic header) and an optional subtitle.
class _ScanHeader extends StatelessWidget {
  const _ScanHeader({this.subtitle});

  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const BrandMark(size: 36),
            const SizedBox(width: 10),
            Expanded(
              child: ExcludeSemantics(
                child: Text(
                  'Second Look',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  key: ScanScreen.brandKey,
                  style: TextStyle(
                    fontFamily: Tokens.fontFamily,
                    fontWeight: FontWeight.w900,
                    fontSize: 19,
                    height: 1.1,
                    color: Tokens.ink,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            const PebbleGearButton(),
          ],
        ),
        const SizedBox(height: 14),
        Semantics(
          header: true,
          child: const Text(
            'What are you about to throw out?',
            style: TextStyle(
              fontFamily: Tokens.fontFamily,
              fontWeight: FontWeight.w900,
              fontSize: 27,
              height: 1.12,
              color: Tokens.ink,
            ),
          ),
        ),
        if (subtitle != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              subtitle!,
              style: const TextStyle(
                fontFamily: Tokens.fontFamily,
                fontWeight: FontWeight.w700,
                fontSize: 15,
                height: 1.35,
                color: Tokens.muted,
              ),
            ),
          ),
      ],
    );
  }
}

const double _kLinkHeight = 52;
const double _kRecentHeight = 64;
const double _kShutter = 76;

/// The big rounded camera card with the shutter overlapping its bottom edge.
class _Stage extends StatelessWidget {
  const _Stage({
    required this.camera,
    required this.starting,
    required this.frame,
    required this.identifying,
    required this.shutterEnabled,
    required this.onShutter,
  });

  final Widget? camera;
  final bool starting;
  final Uint8List? frame;
  final bool identifying;
  final bool shutterEnabled;
  final VoidCallback onShutter;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: Tokens.pagePad,
          right: Tokens.pagePad,
          top: 14,
          bottom: _kShutter / 2,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Tokens.rSheet),
              boxShadow: Tokens.cardShadow,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(Tokens.rSheet),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const ColoredBox(color: Tokens.ink),
                  ?camera,
                  if (frame != null)
                    Image.memory(
                      frame!,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  if (starting)
                    const Center(
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 3,
                      ),
                    ),
                  if (identifying)
                    ColoredBox(color: Tokens.ink.withValues(alpha: 0.38)),
                  const _Brackets(),
                  if (identifying) const _IdentifyingCard(),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Center(
            child: _Shutter(enabled: shutterEnabled, onTap: onShutter),
          ),
        ),
      ],
    );
  }
}

/// White rounded corner brackets, inset from the card's edge.
class _Brackets extends StatelessWidget {
  const _Brackets();

  @override
  Widget build(BuildContext context) {
    const inset = 26.0;
    return ExcludeSemantics(
      child: Stack(
        children: [
          for (final corner in _Corner.values)
            Positioned(
              left: corner.left ? inset : null,
              right: corner.left ? null : inset,
              top: corner.top ? inset : null,
              bottom: corner.top ? null : inset,
              child: CustomPaint(
                size: const Size(42, 42),
                painter: _BracketPainter(corner: corner),
              ),
            ),
        ],
      ),
    );
  }
}

enum _Corner {
  topLeft(true, true),
  topRight(false, true),
  bottomLeft(true, false),
  bottomRight(false, false);

  const _Corner(this.left, this.top);
  final bool left;
  final bool top;
}

class _BracketPainter extends CustomPainter {
  _BracketPainter({required this.corner});

  final _Corner corner;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 5.0;
    const radius = 18.0;
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.95)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    // Draw the top-left shape, mirrored for the other corners.
    canvas.save();
    if (!corner.left) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    if (!corner.top) {
      canvas.translate(0, size.height);
      canvas.scale(1, -1);
    }
    const inset = stroke / 2;
    final path = Path()
      ..moveTo(inset, size.height)
      ..lineTo(inset, radius + inset)
      ..quadraticBezierTo(inset, inset, radius + inset, inset)
      ..lineTo(size.width, inset);
    canvas.drawPath(path, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BracketPainter old) => old.corner != corner;
}

/// The friendly "working on it" card over the frozen frame.
class _IdentifyingCard extends StatelessWidget {
  const _IdentifyingCard();

  @override
  Widget build(BuildContext context) {
    // Scales down rather than overflowing on a short card at large text.
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: FittedBox(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 260),
            child: PebbleCard(
              radius: Tokens.rHero,
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
              semanticLabel: 'Taking a look. This can take up to 8 seconds.',
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const _ThinkingDots(),
                  const SizedBox(height: 14),
                  const Text(
                    'Taking a look…',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: Tokens.fontFamily,
                      fontWeight: FontWeight.w900,
                      fontSize: 19,
                      color: Tokens.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'This can take a few seconds. Times out after 8.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: Tokens.fontFamily,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      height: 1.3,
                      color: Tokens.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Three dots that bounce in turn; still (and half faded) when motion is
/// reduced.
class _ThinkingDots extends StatefulWidget {
  const _ThinkingDots();

  @override
  State<_ThinkingDots> createState() => _ThinkingDotsState();
}

class _ThinkingDotsState extends State<_ThinkingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  static const _colors = [Tokens.use, Tokens.give, Tokens.toss];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (motionReduced(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = motionReduced(context);
    return ExcludeSemantics(
      child: SizedBox(
        key: ScanScreen.progressKey,
        height: 30,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < 3; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Transform.translate(
                    offset: Offset(
                      0,
                      reduced
                          ? 0
                          : -10 *
                                math.max(
                                  0,
                                  math.sin(
                                    (_controller.value - i * 0.16) *
                                        2 *
                                        math.pi,
                                  ),
                                ),
                    ),
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: reduced
                            ? _colors[i].withValues(alpha: 0.6)
                            : _colors[i],
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Shutter extends StatelessWidget {
  const _Shutter({required this.enabled, required this.onTap});

  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: enabled,
      label: 'Scan item',
      excludeSemantics: true,
      onTap: enabled ? onTap : null,
      child: Opacity(
        opacity: enabled ? 1 : 0.45,
        child: PressScale(
          key: ScanScreen.shutterKey,
          onTap: enabled ? onTap : null,
          scale: 0.9,
          child: Container(
            width: _kShutter,
            height: _kShutter,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Tokens.ink,
              boxShadow: [
                // A bg-coloured ring so the shutter reads as cut out of the
                // card, then a soft drop shadow in the ink hue.
                const BoxShadow(color: Tokens.bg, spreadRadius: 8),
                ...Tokens.shadow(Tokens.ink, blur: 24, dy: 12, alpha: 0.35),
              ],
            ),
            child: Container(
              width: 34,
              height: 34,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Not sure? Pick from a list": the quiet way in that needs no camera.
class _PickFromListLink extends StatelessWidget {
  const _PickFromListLink({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const text = 'Not sure? Pick from a list';
    return PressScale(
      key: ScanScreen.pickFromListKey,
      onTap: onTap,
      semanticLabel: text,
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: _kLinkHeight),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: Tokens.fontFamily,
                fontWeight: FontWeight.w800,
                fontSize: 15,
                color: Tokens.giveInk,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RecentStrip extends ConsumerWidget {
  const _RecentStrip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scans = ref.watch(recentScansProvider).value ?? const <ScanResult>[];
    if (scans.isEmpty) return const SizedBox.shrink();
    final rules = ref.watch(ruleBookProvider).value;

    return SizedBox(
      key: ScanScreen.recentStripKey,
      height: _kRecentHeight,
      child: Row(
        children: [
          const Padding(
            padding: EdgeInsets.only(left: Tokens.pagePad, right: 10),
            child: Text(
              'Recent',
              style: TextStyle(
                fontFamily: Tokens.fontFamily,
                fontWeight: FontWeight.w800,
                fontSize: 14,
                color: Tokens.muted,
              ),
            ),
          ),
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(right: Tokens.pagePad),
              itemCount: scans.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (context, i) {
                final scan = scans[i];
                final rule = rules?.byId(scan.categoryId);
                final options = decide(scan, rule);
                return _MiniTile(
                  key: ValueKey('recent-tile-$i'),
                  index: i,
                  scan: scan,
                  emoji: (rule?.emoji.isNotEmpty ?? false) ? rule!.emoji : null,
                  tier: options.isEmpty ? null : options.first.tier,
                  onTap: () {
                    tapHaptic(ref);
                    context.push('/result', extra: ResultArgs(scan: scan));
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniTile extends StatelessWidget {
  const _MiniTile({
    super.key,
    required this.index,
    required this.scan,
    required this.emoji,
    required this.tier,
    required this.onTap,
  });

  final int index;
  final ScanResult scan;
  final String? emoji;
  final Tier? tier;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressScale(
      onTap: onTap,
      semanticLabel: '${scan.itemName}, open result',
      excludeSemantics: true,
      scale: 0.92,
      // 48 dp tap target around the 46 dp visual tile.
      child: SizedBox(
        width: 50,
        height: 56,
        child: Center(
          child: Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: Tokens.surface,
              borderRadius: BorderRadius.circular(16),
              boxShadow: Tokens.cardShadow,
            ),
            alignment: Alignment.center,
            child: Stack(
              alignment: Alignment.center,
              children: [
                emoji != null
                    ? Text(emoji!, style: const TextStyle(fontSize: 22))
                    : Icon(kindIcon(scan.kind), size: 22, color: Tokens.ink),
                Positioned(
                  bottom: 5,
                  child: Container(
                    key: ValueKey('recent-tier-$index'),
                    width: 16,
                    height: 4,
                    decoration: BoxDecoration(
                      color: tier == null
                          ? Tokens.faint
                          : Tokens.tierColor(tier!),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Camera is off": no dead end, the list is one tap away.
class _CameraOff extends StatelessWidget {
  const _CameraOff();

  @override
  Widget build(BuildContext context) {
    return PebbleScaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _ScanHeader(),
          const SizedBox(height: 20),
          PebbleCard(
            radius: Tokens.rHero,
            padding: const EdgeInsets.fromLTRB(22, 28, 22, 22),
            child: Column(
              children: [
                const Medallion(emoji: '📷', size: 88),
                const SizedBox(height: 20),
                const Text(
                  'Camera is off',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: Tokens.fontFamily,
                    fontWeight: FontWeight.w900,
                    fontSize: 22,
                    color: Tokens.ink,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Allow camera access in Settings to scan items, or choose '
                  'what it is from a list.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: Tokens.fontFamily,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    height: 1.4,
                    color: Tokens.muted,
                  ),
                ),
                const SizedBox(height: 22),
                PebbleButton(
                  label: 'Open Settings',
                  onPressed: Geolocator.openAppSettings,
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          _PickFromListLink(
            onTap: () => context.push('/result', extra: const ResultArgs()),
          ),
          SizedBox(height: MediaQuery.paddingOf(context).bottom),
        ],
      ),
    );
  }
}

/// "AI scanning is off": nothing is captured or sent, the list is the way in.
class _AiOff extends ConsumerWidget {
  const _AiOff();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PebbleScaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _ScanHeader(),
          const SizedBox(height: 20),
          PebbleCard(
            key: ScanScreen.aiOffKey,
            radius: Tokens.rHero,
            padding: const EdgeInsets.fromLTRB(22, 28, 22, 22),
            child: Column(
              children: [
                const Medallion(
                  emoji: '🔒',
                  size: 88,
                  tint: Tokens.giveTint,
                  shadowColor: Tokens.give,
                ),
                const SizedBox(height: 20),
                const Text(
                  'AI scanning is off',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: Tokens.fontFamily,
                    fontWeight: FontWeight.w900,
                    fontSize: 22,
                    color: Tokens.ink,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'No photos are taken or sent anywhere. Choose what it is '
                  "from a list and we'll tell you the best thing to do.",
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: Tokens.fontFamily,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    height: 1.4,
                    color: Tokens.muted,
                  ),
                ),
                const SizedBox(height: 22),
                PebbleButton(
                  label: 'Pick from a list',
                  onPressed: () {
                    tapHaptic(ref);
                    context.push('/result', extra: const ResultArgs());
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          PressScale(
            key: ScanScreen.aiOffSettingsKey,
            onTap: () {
              tapHaptic(ref);
              context.push('/settings');
            },
            semanticLabel: 'Turn on AI scanning in Settings',
            excludeSemantics: true,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _kLinkHeight),
              child: const Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                  child: Text(
                    'Turn on AI scanning in Settings',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: Tokens.fontFamily,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                      color: Tokens.giveInk,
                    ),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(height: MediaQuery.paddingOf(context).bottom),
        ],
      ),
    );
  }
}
