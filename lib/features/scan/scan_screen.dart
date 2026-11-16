import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';

import '../../core/decision_engine.dart';
import '../../core/models.dart';
import '../../data/scan_api.dart';
import '../../providers.dart';
import '../../theme/tokens.dart';
import '../result/result_args.dart';
import '../shared/kind_icon.dart';
import 'camera_gateway.dart';

const Color _camBackground = Tokens.camBackground;
const Color _camMuted = Tokens.camMuted;

/// True while the Scan tab shows the camera (dark ground), false on the
/// "Camera is off" page; the shell reads it to pick the nav bar's look.
final cameraBackdropProvider =
    NotifierProvider<CameraBackdrop, bool>(CameraBackdrop.new);

class CameraBackdrop extends Notifier<bool> {
  @override
  bool build() => true;

  void set(bool dark) => state = dark;
}

/// Last scans, newest first. Errors read as an empty list: the strip is a
/// convenience and must never break the screen.
final recentScansProvider =
    FutureProvider.autoDispose<List<ScanResult>>((ref) async {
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

  @override
  ConsumerState<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends ConsumerState<ScanScreen>
    with WidgetsBindingObserver {
  late final CameraGateway _camera = ref.read(cameraGatewayProvider);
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startCamera();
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
    final want = _visible && _foreground;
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
        (_status == _CameraStatus.starting && !_visible)) {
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
    // Deferred: this can run from initState, where provider writes are not
    // allowed.
    scheduleMicrotask(() {
      if (!mounted) return;
      ref
          .read(cameraBackdropProvider.notifier)
          .set(status != _CameraStatus.denied);
    });
  }

  Future<void> _onShutter() async {
    if (_identifying || _status != _CameraStatus.ready) return;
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
        ? ResultArgs(scan: result)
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
    if (_status == _CameraStatus.denied) return const _CameraOff();
    return Scaffold(
      backgroundColor: _camBackground,
      body: _buildCamera(context),
    );
  }

  Widget _buildCamera(BuildContext context) {
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final ready = _status == _CameraStatus.ready;
    final bracketColor = _identifying ? Tokens.toss : Tokens.paper;
    final frame = _frozenFrame;

    return Stack(
      fit: StackFit.expand,
      children: [
        if (ready) Positioned.fill(child: _camera.preview()),
        if (frame != null)
          Positioned.fill(
            child: Image.memory(
              frame,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        if (_status == _CameraStatus.starting)
          const Center(child: CircularProgressIndicator(color: Tokens.paper)),
        SafeArea(
          child: Stack(
            children: [
              for (final corner in _Corner.values)
                Positioned(
                  left: corner.left ? 48 : null,
                  right: corner.left ? null : 48,
                  top: corner.top ? 72 : null,
                  bottom: corner.top ? null : 200,
                  child: _Bracket(corner: corner, color: bracketColor),
                ),
              Positioned(
                top: 14,
                left: 0,
                right: 0,
                child: Center(
                  child: _HintPill(
                    text: _identifying
                        ? 'Identifying…'
                        : "Point at something you're about to throw out",
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _BottomPanel(
                  identifying: _identifying,
                  reducedMotion: reduced,
                  shutterEnabled: ready && !_identifying,
                  onShutter: _onShutter,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HintPill extends StatelessWidget {
  const _HintPill({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: _camBackground.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontFamily: Tokens.bodyFont,
          fontSize: 14,
          color: Tokens.paper,
        ),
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

class _Bracket extends StatelessWidget {
  const _Bracket({required this.corner, required this.color});

  final _Corner corner;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: CustomPaint(
        size: const Size(34, 34),
        painter: _BracketPainter(corner: corner, color: color),
      ),
    );
  }
}

class _BracketPainter extends CustomPainter {
  _BracketPainter({required this.corner, required this.color});

  final _Corner corner;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 3.0;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;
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
      ..lineTo(inset, 6 + inset)
      ..quadraticBezierTo(inset, inset, 6 + inset, inset)
      ..lineTo(size.width, inset);
    canvas.drawPath(path, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BracketPainter old) =>
      old.color != color || old.corner != corner;
}

class _BottomPanel extends ConsumerWidget {
  const _BottomPanel({
    required this.identifying,
    required this.reducedMotion,
    required this.shutterEnabled,
    required this.onShutter,
  });

  final bool identifying;
  final bool reducedMotion;
  final bool shutterEnabled;
  final VoidCallback onShutter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, _camBackground],
          stops: const [0, 0.38],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (identifying) ...[
            _Progress(reducedMotion: reducedMotion),
            const SizedBox(height: 12),
            const Text(
              'This can take a few seconds. Times out after 8.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: Tokens.bodyFont,
                fontSize: 13,
                color: _camMuted,
              ),
            ),
          ] else
            const _RecentStrip(),
          const SizedBox(height: 12),
          Center(
            child: _Shutter(enabled: shutterEnabled, onTap: onShutter),
          ),
        ],
      ),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.reducedMotion});

  final bool reducedMotion;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      key: ScanScreen.progressKey,
      borderRadius: BorderRadius.circular(3),
      child: LinearProgressIndicator(
        // Static 62% bar when animations are off, as in the design.
        value: reducedMotion ? 0.62 : null,
        minHeight: 6,
        backgroundColor: const Color(0xFF2A332E),
        color: Tokens.paper,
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
      child: Opacity(
        opacity: enabled ? 1 : 0.35,
        child: GestureDetector(
          key: ScanScreen.shutterKey,
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? onTap : null,
          child: Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Tokens.paper, width: 4),
            ),
            alignment: Alignment.center,
            child: Container(
              width: 58,
              height: 58,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Tokens.paper,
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
      height: 48,
      child: Row(
        children: [
          const Padding(
            padding: EdgeInsets.only(right: 12),
            child: Text(
              'Recent',
              style: TextStyle(
                fontFamily: Tokens.bodyFont,
                fontSize: 13,
                color: _camMuted,
              ),
            ),
          ),
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: scans.length,
              separatorBuilder: (_, _) => const SizedBox(width: 4),
              itemBuilder: (context, i) {
                final scan = scans[i];
                final options = decide(scan, rules?.byId(scan.categoryId));
                return _MiniTile(
                  key: ValueKey('recent-tile-$i'),
                  scan: scan,
                  tier: options.isEmpty ? null : options.first.tier,
                  onTap: () async {
                    await context.push('/result', extra: ResultArgs(scan: scan));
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
    required this.scan,
    required this.tier,
    required this.onTap,
  });

  final ScanResult scan;
  final Tier? tier;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '${scan.itemName}, open result',
      // 48 dp tap target around the 44 dp visual tile.
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: const Color(0xFF222B26),
                borderRadius: BorderRadius.circular(4),
                border: Border(
                  bottom: BorderSide(
                    color: tier == null ? Tokens.ink : Tokens.tierColor(tier!),
                    width: 4,
                  ),
                ),
              ),
              alignment: Alignment.center,
              child: Icon(kindIcon(scan.kind), size: 24, color: Tokens.paper),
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
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.photo_camera_outlined,
                    size: 56, color: Tokens.ink2),
                const SizedBox(height: 12),
                Text('Camera is off',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: 300),
                  child: Text(
                    'Allow camera access in Settings to scan items, or choose '
                    'what it is from a list.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: Tokens.bodyFont,
                      fontSize: 15,
                      color: Tokens.ink2,
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: Geolocator.openAppSettings,
                    child: const Text('Open Settings'),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Tokens.ink,
                      minimumSize: const Size(64, 48),
                      shape: const StadiumBorder(),
                      side: const BorderSide(color: Tokens.ink, width: 2),
                      textStyle: const TextStyle(
                        fontFamily: Tokens.bodyFont,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onPressed: () =>
                        context.push('/result', extra: const ResultArgs()),
                    child: const Text('Pick from list'),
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
