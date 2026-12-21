import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'data/settings_repo.dart';

/// The app is portrait-only (camera preview and layouts assume it). The
/// platform manifests say the same; this covers the runtime side.
Future<void> lockPortrait() =>
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

typedef SupabaseInitializer = Future<void> Function(String url, String key);

Future<void> _initialize(String url, String key) =>
    Supabase.initialize(url: url, publishableKey: key);

/// Drops trailing slashes: the Supabase client does not trim them, so
/// `getPublicUrl` would yield `...co//storage/...`, which the listing
/// photo_url policy rejects.
String trimTrailingSlashes(String url) => url.replaceFirst(RegExp(r'/+$'), '');

/// Starts Supabase when [url] and [key] are both set. Returns whether it
/// started. A failure (for example a malformed URL define) is swallowed so it
/// can never block launch: the app then runs in its offline-capable mode, with
/// scans, listings and the diversion mirror unavailable.
Future<bool> initSupabaseSafely(
  String url,
  String key, {
  SupabaseInitializer initialize = _initialize,
}) async {
  if (url.isEmpty || key.isEmpty) return false;
  try {
    await initialize(trimTrailingSlashes(url), key);
    return true;
  } catch (_) {
    return false;
  }
}

/// Reads persisted settings so the first frame already uses them. Never
/// throws: any failure yields the defaults.
Future<AppSettings> loadInitialSettings({SettingsRepo? repo}) async {
  try {
    return await (repo ?? SettingsRepo()).load();
  } catch (_) {
    return const AppSettings();
  }
}
