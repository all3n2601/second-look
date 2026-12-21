import 'package:shared_preferences/shared_preferences.dart';

enum DistanceUnit { metric, imperial }

enum ReduceMotion { system, on, off }

enum TextScaleChoice {
  small(0.9),
  normal(1.0),
  large(1.2);

  const TextScaleChoice(this.factor);

  /// Multiplier applied on top of the system text scale.
  final double factor;
}

/// Search radii offered in Settings, in km.
const List<double> kSearchRadiiKm = [2, 5, 10, 25];

/// Immutable user preferences. Defaults are the first-run values.
class AppSettings {
  const AppSettings({
    this.units = DistanceUnit.imperial,
    this.searchRadiusKm = 10,
    this.haptics = true,
    this.reduceMotion = ReduceMotion.system,
    this.textScale = TextScaleChoice.normal,
    this.identifyWithAi = true,
    this.useLocation = true,
    this.saveScanHistory = true,
    this.showDemoListings = true,
    this.showCo2 = true,
    this.showHazardNudges = true,
  });

  final DistanceUnit units;
  final double searchRadiusKm;
  final bool haptics;
  final ReduceMotion reduceMotion;
  final TextScaleChoice textScale;

  /// False: Scan goes straight to the manual picker; no photo leaves the device.
  final bool identifyWithAi;

  /// False: no GPS; bundled seed data and the default centre are used.
  final bool useLocation;

  /// The on-device scan cache.
  final bool saveScanHistory;
  final bool showDemoListings;
  final bool showCo2;

  /// Optional extra reminder lines. The core "don't put it in the bin" line is
  /// always shown regardless.
  final bool showHazardNudges;

  AppSettings copyWith({
    DistanceUnit? units,
    double? searchRadiusKm,
    bool? haptics,
    ReduceMotion? reduceMotion,
    TextScaleChoice? textScale,
    bool? identifyWithAi,
    bool? useLocation,
    bool? saveScanHistory,
    bool? showDemoListings,
    bool? showCo2,
    bool? showHazardNudges,
  }) => AppSettings(
    units: units ?? this.units,
    searchRadiusKm: searchRadiusKm ?? this.searchRadiusKm,
    haptics: haptics ?? this.haptics,
    reduceMotion: reduceMotion ?? this.reduceMotion,
    textScale: textScale ?? this.textScale,
    identifyWithAi: identifyWithAi ?? this.identifyWithAi,
    useLocation: useLocation ?? this.useLocation,
    saveScanHistory: saveScanHistory ?? this.saveScanHistory,
    showDemoListings: showDemoListings ?? this.showDemoListings,
    showCo2: showCo2 ?? this.showCo2,
    showHazardNudges: showHazardNudges ?? this.showHazardNudges,
  );

  @override
  bool operator ==(Object other) =>
      other is AppSettings &&
      other.units == units &&
      other.searchRadiusKm == searchRadiusKm &&
      other.haptics == haptics &&
      other.reduceMotion == reduceMotion &&
      other.textScale == textScale &&
      other.identifyWithAi == identifyWithAi &&
      other.useLocation == useLocation &&
      other.saveScanHistory == saveScanHistory &&
      other.showDemoListings == showDemoListings &&
      other.showCo2 == showCo2 &&
      other.showHazardNudges == showHazardNudges;

  @override
  int get hashCode => Object.hash(
    units,
    searchRadiusKm,
    haptics,
    reduceMotion,
    textScale,
    identifyWithAi,
    useLocation,
    saveScanHistory,
    showDemoListings,
    showCo2,
    showHazardNudges,
  );

  @override
  String toString() =>
      'AppSettings(units: $units, radius: $searchRadiusKm, '
      'haptics: $haptics, motion: $reduceMotion, text: $textScale, '
      'ai: $identifyWithAi, location: $useLocation, history: $saveScanHistory, '
      'demo: $showDemoListings, co2: $showCo2, nudges: $showHazardNudges)';
}

/// Persists [AppSettings] in shared_preferences. Unknown or corrupt stored
/// values fall back to the default for that field.
class SettingsRepo {
  SettingsRepo({Future<SharedPreferences> Function()? prefs})
    : _prefs = prefs ?? SharedPreferences.getInstance;

  /// Repo over an already-loaded instance (tests, bootstrap).
  SettingsRepo.withPrefs(SharedPreferences prefs)
    : _prefs = (() => Future.value(prefs));

  final Future<SharedPreferences> Function() _prefs;

  static const keyUnits = 'settings.units';
  static const keyRadius = 'settings.search_radius_km';
  static const keyHaptics = 'settings.haptics';
  static const keyReduceMotion = 'settings.reduce_motion';
  static const keyTextScale = 'settings.text_scale';
  static const keyIdentifyWithAi = 'settings.identify_with_ai';
  static const keyUseLocation = 'settings.use_location';
  static const keySaveScanHistory = 'settings.save_scan_history';
  static const keyShowDemoListings = 'settings.show_demo_listings';
  static const keyShowCo2 = 'settings.show_co2';
  static const keyShowHazardNudges = 'settings.show_hazard_nudges';

  static const _allKeys = [
    keyUnits,
    keyRadius,
    keyHaptics,
    keyReduceMotion,
    keyTextScale,
    keyIdentifyWithAi,
    keyUseLocation,
    keySaveScanHistory,
    keyShowDemoListings,
    keyShowCo2,
    keyShowHazardNudges,
  ];

  static T _enum<T extends Enum>(List<T> values, String? name, T fallback) {
    for (final v in values) {
      if (v.name == name) return v;
    }
    return fallback;
  }

  Future<AppSettings> load() async {
    const d = AppSettings();
    try {
      final p = await _prefs();
      final radius = p.getDouble(keyRadius);
      return AppSettings(
        units: _enum(DistanceUnit.values, p.getString(keyUnits), d.units),
        searchRadiusKm: radius != null && kSearchRadiiKm.contains(radius)
            ? radius
            : d.searchRadiusKm,
        haptics: p.getBool(keyHaptics) ?? d.haptics,
        reduceMotion: _enum(
          ReduceMotion.values,
          p.getString(keyReduceMotion),
          d.reduceMotion,
        ),
        textScale: _enum(
          TextScaleChoice.values,
          p.getString(keyTextScale),
          d.textScale,
        ),
        identifyWithAi: p.getBool(keyIdentifyWithAi) ?? d.identifyWithAi,
        useLocation: p.getBool(keyUseLocation) ?? d.useLocation,
        saveScanHistory: p.getBool(keySaveScanHistory) ?? d.saveScanHistory,
        showDemoListings: p.getBool(keyShowDemoListings) ?? d.showDemoListings,
        showCo2: p.getBool(keyShowCo2) ?? d.showCo2,
        showHazardNudges: p.getBool(keyShowHazardNudges) ?? d.showHazardNudges,
      );
    } catch (_) {
      return d;
    }
  }

  Future<void> save(AppSettings s) async {
    final p = await _prefs();
    await p.setString(keyUnits, s.units.name);
    await p.setDouble(keyRadius, s.searchRadiusKm);
    await p.setBool(keyHaptics, s.haptics);
    await p.setString(keyReduceMotion, s.reduceMotion.name);
    await p.setString(keyTextScale, s.textScale.name);
    await p.setBool(keyIdentifyWithAi, s.identifyWithAi);
    await p.setBool(keyUseLocation, s.useLocation);
    await p.setBool(keySaveScanHistory, s.saveScanHistory);
    await p.setBool(keyShowDemoListings, s.showDemoListings);
    await p.setBool(keyShowCo2, s.showCo2);
    await p.setBool(keyShowHazardNudges, s.showHazardNudges);
  }

  /// Removes every stored setting (the next [load] returns the defaults).
  Future<void> clear() async {
    final p = await _prefs();
    for (final k in _allKeys) {
      await p.remove(k);
    }
  }
}
