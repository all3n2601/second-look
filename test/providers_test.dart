import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:second_look/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeGateway implements LocationGateway {
  _FakeGateway(this._fn);
  final Future<LatLng?> Function() _fn;
  @override
  Future<LatLng?> current() => _fn();
}

ProviderContainer _container(LocationGateway gateway, {Duration? timeout}) {
  final c = ProviderContainer(
    overrides: [
      locationGatewayProvider.overrideWithValue(gateway),
      if (timeout != null)
        appConfigProvider.overrideWithValue(
          AppConfig(
            supabaseUrl: '',
            supabaseAnonKey: '',
            locationTimeout: timeout,
          ),
        ),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('deviceId is generated once and reused', () async {
    SharedPreferences.setMockInitialValues({});
    final first = ProviderContainer();
    addTearDown(first.dispose);
    final id = await first.read(deviceIdProvider.future);
    expect(id, isNotEmpty);
    expect(first.read(deviceIdProvider).value, id);

    // A fresh container (simulating a restart) reads the persisted value.
    final second = ProviderContainer();
    addTearDown(second.dispose);
    expect(await second.read(deviceIdProvider.future), id);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('device_id'), id);
  });

  test('location denied falls back to Northeastern and flags isFallback',
      () async {
    final c = _container(_FakeGateway(() async => null));
    final loc = await c.read(locationProvider.future);
    expect(loc.point, kFallbackLocation);
    expect(loc.isFallback, isTrue);
  });

  test('location error falls back and flags isFallback', () async {
    final c = _container(_FakeGateway(() async => throw StateError('boom')));
    final loc = await c.read(locationProvider.future);
    expect(loc.point, kFallbackLocation);
    expect(loc.isFallback, isTrue);
  });

  test('location granted returns the real point with isFallback false',
      () async {
    const p = LatLng(42.36, -71.06);
    final c = _container(_FakeGateway(() async => p));
    final loc = await c.read(locationProvider.future);
    expect(loc.point, p);
    expect(loc.isFallback, isFalse);
  });

  test('location timeout falls back and flags isFallback', () async {
    final c = _container(
      _FakeGateway(() => Completer<LatLng?>().future),
      timeout: const Duration(milliseconds: 20),
    );
    final loc = await c.read(locationProvider.future);
    expect(loc.point, kFallbackLocation);
    expect(loc.isFallback, isTrue);
  });
}
