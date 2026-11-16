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
import '../result/result_screen.dart';
import 'camera_gateway.dart';

const Color _camBackground = Color(0xFF0E1411);
const Color _camMuted = Color(0xFF8E9A94);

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

enum _CameraStatus { starting, ready, denied, paused }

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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _initGeneration++;
    _camera.dispose();
    super.dispose();
  }

  Future<void> _startCamera() async {
    final generation = ++_initGeneration;
    if (mounted) setState(() => _status = _CameraStatus.starting);
    final ok = await _camera.init();
    if (!mounted || generation != _initGeneration) return;
    setState(() => _status = ok ? _CameraStatus.ready : _CameraStatus.denied);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Only `paused`: iOS shows its permission prompt as `inactive`, which
    // must not tear down a camera that is still starting.
    if (state == AppLifecycleState.paused && _status == _CameraStatus.ready) {
      _initGeneration++;
      _camera.dispose();
      setState(() => _status = _CameraStatus.paused);
    } else if (state == AppLifecycleState.resumed &&
        (_status == _CameraStatus.paused || _status == _CameraStatus.denied)) {
      // Also retries after the user granted access in Settings.
      _startCamera();
    }
  }

  Future<void> _onShutter() async {
    if (_identifying || _status != _CameraStatus.ready) return;
    setState(() => _identifying = true);

    final Uint8List bytes;
    try {
      bytes = await _camera.capture();
    } catch (_) {
      if (!mounted) return;
      setState(() => _identifying = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't take the photo. Try again.")),
      );
      return;
    }
    if (!mounted) return;
    setState(() => _frozenFrame = bytes);

    ScanOutcome outcome;
    try {
      final api = await ref.read(scanApiProvider.future);
      outcome = await api.identify(bytes);
    } catch (_) {
      outcome = const ScanOutcome.failed(ScanFailure.offline);
    }
    if (!mounted) return;
    setState(() {
      _identifying = false;
      _frozenFrame = null;
    });

    final result = outcome.result;
    final args = result != null
        ? ResultArgs(scan: result)
        : ResultArgs(failure: outcome.failure ?? ScanFailure.unrecognized);
    ref.invalidate(recentScansProvider);
    await context.push('/result', extra: args);
    if (mounted) ref.invalidate(recentScansProvider);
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
        if (!ready)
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
                child: Center(child: _HintPill(
                  text: _identifying
                      ? 'Identifying…'
                      : "Point at something you're about to throw out",
                )),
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
              'Usually takes about 3 seconds. Times out after 8.',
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
      height: 44,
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
              separatorBuilder: (_, _) => const SizedBox(width: 8),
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
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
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
    );
  }
}

/// Pictogram stand-in per item kind (the design uses per-item drawings).
IconData kindIcon(ItemKind kind) => switch (kind) {
      ItemKind.food => Icons.restaurant,
      ItemKind.hazardous => Icons.warning_amber_rounded,
      ItemKind.object => Icons.inventory_2_outlined,
      ItemKind.unknown => Icons.help_outline,
    };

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
