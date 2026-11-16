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
import 'data/diversion_repo.dart';
import 'data/dropoff_repo.dart';
import 'data/listing_repo.dart';
import 'data/photo_picker.dart';
import 'data/scan_api.dart';
import 'data/scan_cache.dart';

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

final scanCacheProvider = Provider<ScanCache>((ref) {
  final cache = SqfliteScanCache();
  ref.onDispose(cache.close);
  return cache;
});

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
  );
});

final dropOffRepoProvider = FutureProvider<DropOffRepo>((ref) async {
  final rules = await ref.watch(ruleBookProvider.future);
  return DropOffRepo(
    client: ref.watch(httpClientProvider),
    rules: rules,
    loadAsset: rootBundle.loadString,
  );
});

/// Backend seam for the swap board. Fails soft when Supabase is not
/// configured (see [SupabaseListingStore]).
final listingStoreProvider = Provider<ListingStore>(
  (ref) => SupabaseListingStore(),
);

final listingRepoProvider = Provider<ListingRepo>(
  (ref) => ListingRepo(ref.watch(listingStoreProvider)),
);

final photoPickerProvider = Provider<PhotoPicker>(
  (ref) => ImagePickerPhotoPicker(),
);

// --- Diversion log ---------------------------------------------------------

/// Local diversion log (source of truth for the Impact screen) with a
/// best-effort Supabase mirror.
final diversionRepoProvider = Provider<DiversionRepo>((ref) {
  final repo = SqfliteDiversionRepo(
    deviceId: () => ref.read(deviceIdProvider.future),
    scanCache: ref.watch(scanCacheProvider),
  );
  ref.onDispose(repo.close);
  return repo;
});

final diversionSummaryProvider = FutureProvider.autoDispose<DiversionSummary>(
  (ref) => ref.watch(diversionRepoProvider).summary(),
);

/// Logs one diversion and refreshes the Impact summary. Throws when the local
/// write fails.
typedef DiversionLogger = Future<void> Function(Tier tier, DisposalRule rule);

final diversionLoggerProvider = Provider<DiversionLogger>(
  (ref) => (tier, rule) async {
    await ref.read(diversionRepoProvider).log(tier: tier, rule: rule);
    ref.invalidate(diversionSummaryProvider);
  },
);
