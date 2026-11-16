import 'dart:async';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'core/disposal_rules.dart';
import 'data/dropoff_repo.dart';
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
    this.locationTimeout = const Duration(seconds: 6),
  });

  final String supabaseUrl;
  final String supabaseAnonKey;

  /// Upper bound on waiting for [LocationGateway.current].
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
  const GeolocatorLocationGateway({
    this.timeout = const Duration(seconds: 5),
  });

  final Duration timeout;

  @override
  Future<LatLng?> current() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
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

final locationProvider = FutureProvider<UserLocation>((ref) async {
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

final scanCacheProvider = Provider<ScanCache>((ref) => SqfliteScanCache());

/// [ScanApi] over the Supabase `identify` edge function. When the config is
/// empty the endpoint is invalid and calls fail as offline/unrecognized, which
/// the UI already handles.
final scanApiProvider = FutureProvider<ScanApi>((ref) async {
  final config = ref.watch(appConfigProvider);
  final rules = await ref.watch(ruleBookProvider.future);
  final client = http.Client();
  ref.onDispose(client.close);
  return ScanApi(
    client: client,
    endpoint: Uri.parse('${config.supabaseUrl}/functions/v1/identify'),
    anonKey: config.supabaseAnonKey,
    rules: rules,
    cache: ref.watch(scanCacheProvider),
  );
});

final dropOffRepoProvider = FutureProvider<DropOffRepo>((ref) async {
  final rules = await ref.watch(ruleBookProvider.future);
  final client = http.Client();
  ref.onDispose(client.close);
  return DropOffRepo(
    client: client,
    rules: rules,
    loadAsset: rootBundle.loadString,
  );
});

// Placeholders: created in Task 10 / Task 12, which will retype these.
final listingRepoProvider = Provider<Object>(
  (ref) => throw UnimplementedError('Task 10'),
);

final diversionRepoProvider = Provider<Object>(
  (ref) => throw UnimplementedError('Task 12'),
);
