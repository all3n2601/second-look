import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:second_look/bootstrap.dart';
import 'package:second_look/data/settings_repo.dart';
import 'package:second_look/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<SettingsRepo> _repo([Map<String, Object> initial = const {}]) async {
  SharedPreferences.setMockInitialValues(initial);
  return SettingsRepo.withPrefs(await SharedPreferences.getInstance());
}

void main() {
  test('defaults match the contract', () {
    const s = AppSettings();
    expect(s.units, DistanceUnit.imperial);
    expect(s.searchRadiusKm, 10);
    expect(s.haptics, isTrue);
    expect(s.reduceMotion, ReduceMotion.system);
    expect(s.textScale, TextScaleChoice.normal);
    expect(s.identifyWithAi, isTrue);
    expect(s.useLocation, isTrue);
    expect(s.saveScanHistory, isTrue);
    expect(s.showDemoListings, isTrue);
    expect(s.showCo2, isTrue);
    expect(s.showHazardNudges, isTrue);
  });

  test('load on empty prefs returns defaults', () async {
    expect(await (await _repo()).load(), const AppSettings());
  });

  test('save then load round-trips every field', () async {
    final repo = await _repo();
    const custom = AppSettings(
      units: DistanceUnit.metric,
      searchRadiusKm: 25,
      haptics: false,
      reduceMotion: ReduceMotion.on,
      textScale: TextScaleChoice.large,
      identifyWithAi: false,
      useLocation: false,
      saveScanHistory: false,
      showDemoListings: false,
      showCo2: false,
      showHazardNudges: false,
    );
    await repo.save(custom);
    expect(await repo.load(), custom);
  });

  test('corrupt stored values fall back per field', () async {
    final repo = await _repo({
      SettingsRepo.keyUnits: 'furlongs',
      SettingsRepo.keyRadius: 7.0,
      SettingsRepo.keyTextScale: 'huge',
      SettingsRepo.keyHaptics: false,
    });
    final s = await repo.load();
    expect(s.units, DistanceUnit.imperial);
    expect(s.searchRadiusKm, 10);
    expect(s.textScale, TextScaleChoice.normal);
    expect(s.haptics, isFalse);
  });

  test('clear removes everything', () async {
    final repo = await _repo();
    await repo.save(const AppSettings(haptics: false, showCo2: false));
    await repo.clear();
    expect(await repo.load(), const AppSettings());
  });

  test('copyWith, equality and hashCode', () {
    const a = AppSettings();
    expect(a.copyWith(), a);
    expect(a.copyWith(showCo2: false), isNot(a));
    expect(
      a.copyWith(showCo2: false).hashCode,
      a.copyWith(showCo2: false).hashCode,
    );
  });

  test('loadInitialSettings never throws and returns stored values', () async {
    final repo = await _repo({SettingsRepo.keyHaptics: false});
    expect((await loadInitialSettings(repo: repo)).haptics, isFalse);
    final broken = SettingsRepo(prefs: () => throw StateError('boom'));
    expect(await loadInitialSettings(repo: broken), const AppSettings());
  });

  group('settingsProvider', () {
    test('starts from initialSettingsProvider', () {
      final c = ProviderContainer(
        overrides: [
          initialSettingsProvider.overrideWithValue(
            const AppSettings(units: DistanceUnit.metric),
          ),
        ],
      );
      addTearDown(c.dispose);
      expect(c.read(settingsProvider).units, DistanceUnit.metric);
    });

    test('setters update state and persist', () async {
      final repo = await _repo();
      final c = ProviderContainer(
        overrides: [settingsRepoProvider.overrideWithValue(repo)],
      );
      addTearDown(c.dispose);
      final n = c.read(settingsProvider.notifier);
      n.setUnits(DistanceUnit.metric);
      n.setRadius(5);
      n.setHaptics(false);
      n.setReduceMotion(ReduceMotion.off);
      n.setTextScale(TextScaleChoice.small);
      n.setIdentifyWithAi(false);
      n.setUseLocation(false);
      n.setSaveScanHistory(false);
      n.setShowDemoListings(false);
      n.setShowCo2(false);
      n.setShowHazardNudges(false);
      final s = c.read(settingsProvider);
      expect(s.units, DistanceUnit.metric);
      expect(s.searchRadiusKm, 5);
      expect(s.haptics, isFalse);
      expect(s.reduceMotion, ReduceMotion.off);
      expect(s.textScale, TextScaleChoice.small);
      expect(s.identifyWithAi, isFalse);
      expect(s.useLocation, isFalse);
      expect(s.saveScanHistory, isFalse);
      expect(s.showDemoListings, isFalse);
      expect(s.showCo2, isFalse);
      expect(s.showHazardNudges, isFalse);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(await repo.load(), s);
    });

    test('resetAll restores defaults and clears storage', () async {
      final repo = await _repo();
      final c = ProviderContainer(
        overrides: [settingsRepoProvider.overrideWithValue(repo)],
      );
      addTearDown(c.dispose);
      final n = c.read(settingsProvider.notifier);
      n.setHaptics(false);
      n.setUnits(DistanceUnit.metric);
      await Future<void>.delayed(Duration.zero);
      n.resetAll();
      expect(c.read(settingsProvider), const AppSettings());
      await Future<void>.delayed(Duration.zero);
      expect(await repo.load(), const AppSettings());
    });

    test('a failing store never breaks setters', () {
      final c = ProviderContainer(
        overrides: [
          settingsRepoProvider.overrideWithValue(
            SettingsRepo(prefs: () => throw StateError('x')),
          ),
        ],
      );
      addTearDown(c.dispose);
      c.read(settingsProvider.notifier).setHaptics(false);
      expect(c.read(settingsProvider).haptics, isFalse);
    });

    test(
      'useLocation off makes locationProvider return the fallback without GPS',
      () async {
        final c = ProviderContainer(
          overrides: [
            initialSettingsProvider.overrideWithValue(
              const AppSettings(useLocation: false),
            ),
            locationGatewayProvider.overrideWithValue(_ThrowingGateway()),
          ],
        );
        addTearDown(c.dispose);
        final loc = await c.read(locationProvider.future);
        expect(loc.isFallback, isTrue);
      },
    );
  });
}

class _ThrowingGateway implements LocationGateway {
  @override
  Future<LatLng?> current() => throw StateError('GPS must not be touched');
}
