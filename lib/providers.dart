import 'dart:async';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'core/disposal_rules.dart';
import 'core/models.dart';
import 'data/auth_repo.dart';
import 'data/diversion_repo.dart';
import 'data/dropoff_repo.dart';
import 'data/listing_repo.dart';
import 'data/photo_picker.dart';
import 'data/scan_api.dart';
import 'data/scan_cache.dart';
import 'data/settings_repo.dart';

/// Northeastern University, Boston. Used when the real location is unavailable.
const LatLng kFallbackLocation = LatLng(42.3398, -71.0892);

class UserLocation {
  const UserLocation(this.point, {required this.isFallback});

  final LatLng point;
  final bool isFallback;
}

/// Build-time configuration. Overridable in tests.
class AppConfig {
  const AppConfig({
    this.supabaseUrl = const String.fromEnvironment('SUPABASE_URL'),
    this.supabaseAnonKey = const String.fromEnvironment('SUPABASE_ANON_KEY'),
    this.locationTimeout = const Duration(seconds: 30),
  });

  final String supabaseUrl;
  final String supabaseAnonKey;

  /// Backstop on waiting for [LocationGateway.current]. Generous because it
  /// also spans the first-run permission dialog (the gateway itself bounds only
  /// the position fix).
  final Duration locationTimeout;
}

final appConfigProvider = Provider<AppConfig>((ref) => const AppConfig());

// --- Settings --------------------------------------------------------------

/// Settings loaded before the first frame (see bootstrap.dart); main()
/// overrides this so there is no flash of defaults.
final initialSettingsProvider = Provider<AppSettings>(
  (ref) => const AppSettings(),
);

final settingsRepoProvider = Provider<SettingsRepo>((ref) => SettingsRepo());

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);

/// Holds [AppSettings]. Setters update state synchronously and persist in the
/// background; a failed write never surfaces (the in-memory value still holds).
class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() => ref.read(initialSettingsProvider);

  void _set(AppSettings next) {
    if (next == state) return;
    state = next;
    _persist(next);
  }

  Future<void> _persist(AppSettings s) async {
    try {
      await ref.read(settingsRepoProvider).save(s);
    } catch (_) {}
  }

  void setUnits(DistanceUnit v) => _set(state.copyWith(units: v));
  void setRadius(double km) => _set(state.copyWith(searchRadiusKm: km));
  void setHaptics(bool v) => _set(state.copyWith(haptics: v));
  void setReduceMotion(ReduceMotion v) => _set(state.copyWith(reduceMotion: v));
  void setTextScale(TextScaleChoice v) => _set(state.copyWith(textScale: v));
  void setIdentifyWithAi(bool v) => _set(state.copyWith(identifyWithAi: v));
  void setUseLocation(bool v) => _set(state.copyWith(useLocation: v));
  void setSaveScanHistory(bool v) => _set(state.copyWith(saveScanHistory: v));
  void setShowDemoListings(bool v) => _set(state.copyWith(showDemoListings: v));
  void setShowCo2(bool v) => _set(state.copyWith(showCo2: v));
  void setShowHazardNudges(bool v) => _set(state.copyWith(showHazardNudges: v));

  /// Back to first-run defaults, in memory and on disk.
  void resetAll() {
    state = const AppSettings();
    () async {
      try {
        await ref.read(settingsRepoProvider).clear();
      } catch (_) {}
    }();
  }
}

// --- Accounts --------------------------------------------------------------

/// Accounts are optional. Claims on the swap board still use the device id
/// below, signed in or not.
final authRepoProvider = Provider<AuthRepo>((ref) => createAuthRepo());

/// The signed-in person, or null for guests. Emits the current value first.
final authStateProvider = StreamProvider<AuthUser?>((ref) async* {
  final repo = ref.watch(authRepoProvider);
  yield repo.currentUser;
  yield* repo.userChanges;
});

const _entryChosenKey = 'entry_chosen';

/// Whether the person already signed in or chose guest, read before the first
/// frame (see main.dart) so the splash knows where to go.
final initialEntryChosenProvider = Provider<bool>((ref) => false);

/// Reads the persisted "entry chosen" flag. Never throws.
Future<bool> loadEntryChosen() async {
  try {
    return (await SharedPreferences.getInstance()).getBool(_entryChosenKey) ??
        false;
  } catch (_) {
    return false;
  }
}

final onboardedProvider = NotifierProvider<OnboardedNotifier, bool>(
  OnboardedNotifier.new,
);

/// True once the person signed in or chose "Continue as guest".
class OnboardedNotifier extends Notifier<bool> {
  @override
  bool build() => ref.read(initialEntryChosenProvider);

  Future<void> _persist(bool v) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_entryChosenKey, v);
    } catch (_) {}
  }

  Future<void> markChosen() {
    state = true;
    return _persist(true);
  }

  /// Back to the login screen next time (after sign out).
  Future<void> clear() {
    state = false;
    return _persist(false);
  }
}

// --- Device id -------------------------------------------------------------

const _deviceIdKey = 'device_id';

final deviceIdProvider = FutureProvider<String>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  final existing = prefs.getString(_deviceIdKey);
  if (existing != null && existing.isNotEmpty) return existing;
  final id = const Uuid().v4();
  await prefs.setString(_deviceIdKey, id);
  return id;
});

// --- Location --------------------------------------------------------------

/// Seam over the platform location API so tests can inject fakes.
abstract class LocationGateway {
  /// Current position, or null when unavailable (denied, services off, error,
  /// timeout). Must not throw.
  Future<LatLng?> current();
}

class GeolocatorLocationGateway implements LocationGateway {
  const GeolocatorLocationGateway({this.timeout = const Duration(seconds: 5)});

  final Duration timeout;

  @override
  Future<LatLng?> current() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        // No timeout: the user may take a while to answer the dialog.
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return null;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: timeout,
        ),
      );
      return LatLng(pos.latitude, pos.longitude);
    } catch (_) {
      return null;
    }
  }
}

final locationGatewayProvider = Provider<LocationGateway>(
  (ref) => const GeolocatorLocationGateway(),
);

/// Auto-disposed so each visit re-evaluates (e.g. after the user grants
/// permission or turns location services on).
final locationProvider = FutureProvider.autoDispose<UserLocation>((ref) async {
  const fallback = UserLocation(kFallbackLocation, isFallback: true);
  // Settings > "Use my location" off: never touch GPS.
  if (!ref.watch(settingsProvider.select((s) => s.useLocation))) {
    return fallback;
  }
  final gateway = ref.watch(locationGatewayProvider);
  final timeout = ref.watch(appConfigProvider).locationTimeout;
  try {
    final point = await gateway.current().timeout(timeout);
    if (point == null) return fallback;
    return UserLocation(point, isFallback: false);
  } catch (_) {
    return fallback;
  }
});

// --- Data wiring -----------------------------------------------------------

final ruleBookProvider = FutureProvider<RuleBook>(
  (ref) => RuleBook.load(rootBundle),
);

/// The on-device sqflite store itself. Use [scanCacheProvider], which honours
/// Settings > "Save scan history".
final rawScanCacheProvider = Provider<ScanCache>((ref) {
  final cache = SqfliteScanCache();
  ref.onDispose(cache.close);
  return cache;
});

/// Scan cache gated by Settings > "Save scan history": when off it neither
/// reads nor writes (see [SettingsGatedScanCache]). `clear()` always works and
/// refreshes the Impact summary, whose hazardous count comes from this cache.
final scanCacheProvider = Provider<ScanCache>(
  (ref) => SettingsGatedScanCache(
    ref.watch(rawScanCacheProvider),
    () => ref.read(settingsProvider).saveScanHistory,
    onCleared: () => ref.read(impactRefreshProvider.notifier).bump(),
  ),
);

final httpClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

/// [ScanApi] over the Supabase `identify` and `recipes` edge functions. With an empty config
/// the endpoint is a relative Uri; the client throws on it and
/// `ScanApi.identify` maps that to `ScanFailure.offline`, which the UI handles.
final scanApiProvider = FutureProvider<ScanApi>((ref) async {
  final config = ref.watch(appConfigProvider);
  final rules = await ref.watch(ruleBookProvider.future);
  final base = config.supabaseUrl.replaceFirst(RegExp(r'/+$'), '');
  return ScanApi(
    client: ref.watch(httpClientProvider),
    endpoint: Uri.parse('$base/functions/v1/identify'),
    recipesEndpoint: Uri.parse('$base/functions/v1/recipes'),
    anonKey: config.supabaseAnonKey,
    rules: rules,
    cache: ref.watch(scanCacheProvider),
    // Defence in depth: even if a screen forgets to check the setting, no
    // photo or item name is sent while "Identify with AI" is off.
    identifyEnabled: () => ref.read(settingsProvider).identifyWithAi,
  );
});

final dropOffRepoProvider = FutureProvider<DropOffRepo>((ref) async {
  final rules = await ref.watch(ruleBookProvider.future);
  // Rebuilds (and so re-runs every drop-off / pantry query) when the search
  // distance changes.
  final radiusKm = ref.watch(settingsProvider.select((s) => s.searchRadiusKm));
  return DropOffRepo(
    client: ref.watch(httpClientProvider),
    rules: rules,
    loadAsset: rootBundle.loadString,
    radiusMeters: (radiusKm * 1000).round(),
  );
});

/// Backend seam for the swap board. Fails soft when Supabase is not
/// configured (see [SupabaseListingStore]).
final listingStoreProvider = Provider<ListingStore>(
  (ref) => SupabaseListingStore(),
);

/// Rebuilds when the search distance or "Show demo listings" changes.
final listingRepoProvider = Provider<ListingRepo>((ref) {
  final radiusKm = ref.watch(settingsProvider.select((s) => s.searchRadiusKm));
  final showDemo = ref.watch(
    settingsProvider.select((s) => s.showDemoListings),
  );
  return ListingRepo(
    ref.watch(listingStoreProvider),
    defaultRadiusMeters: radiusKm * 1000,
    includeDemo: showDemo,
  );
});

final photoPickerProvider = Provider<PhotoPicker>(
  (ref) => ImagePickerPhotoPicker(),
);

// --- Diversion log ---------------------------------------------------------

/// Bumped when stored data the Impact summary reads is wiped, so the summary
/// recomputes. (A provider cannot `invalidate` one that depends on it, so the
/// repos signal through this instead.)
final impactRefreshProvider = NotifierProvider<ImpactRefresh, int>(
  ImpactRefresh.new,
);

class ImpactRefresh extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

/// Local diversion log (source of truth for the Impact screen) with a
/// best-effort Supabase mirror. [DiversionRepo.clearAll] refreshes the Impact
/// summary.
final diversionRepoProvider = Provider<DiversionRepo>((ref) {
  final repo = SqfliteDiversionRepo(
    deviceId: () => ref.read(deviceIdProvider.future),
    scanCache: ref.watch(scanCacheProvider),
  );
  ref.onDispose(repo.close);
  return _RefreshingDiversionRepo(
    repo,
    () => ref.read(impactRefreshProvider.notifier).bump(),
  );
});

final FutureProvider<DiversionSummary> diversionSummaryProvider =
    FutureProvider.autoDispose<DiversionSummary>((ref) {
      ref.watch(impactRefreshProvider);
      return ref.watch(diversionRepoProvider).summary();
    });

/// Refreshes the Impact summary after the log is cleared.
class _RefreshingDiversionRepo implements DiversionRepo {
  _RefreshingDiversionRepo(this._inner, this._onCleared);

  final DiversionRepo _inner;
  final void Function() _onCleared;

  @override
  Future<void> log({required Tier tier, required DisposalRule rule}) =>
      _inner.log(tier: tier, rule: rule);

  @override
  Future<DiversionSummary> summary() => _inner.summary();

  @override
  Future<void> clearAll() async {
    await _inner.clearAll();
    _onCleared();
  }
}

/// Logs one diversion and refreshes the Impact summary. Throws when the local
/// write fails.
typedef DiversionLogger = Future<void> Function(Tier tier, DisposalRule rule);

final diversionLoggerProvider = Provider<DiversionLogger>(
  (ref) => (tier, rule) async {
    await ref.read(diversionRepoProvider).log(tier: tier, rule: rule);
    ref.invalidate(diversionSummaryProvider);
  },
);
