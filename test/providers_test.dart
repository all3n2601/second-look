import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart' as http_testing;
import 'package:image/image.dart' as img;
import 'package:latlong2/latlong.dart';
import 'package:second_look/core/disposal_rules.dart';
import 'package:second_look/data/scan_api.dart';
import 'package:second_look/data/scan_cache.dart';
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

/// Reads the (auto-disposed) location provider with a listener attached.
Future<UserLocation> _readLocation(ProviderContainer c) {
  c.listen(locationProvider, (_, _) {});
  return c.read(locationProvider.future);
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

  test(
    'location denied falls back to Northeastern and flags isFallback',
    () async {
      final c = _container(_FakeGateway(() async => null));
      final loc = await _readLocation(c);
      expect(loc.point, kFallbackLocation);
      expect(loc.isFallback, isTrue);
    },
  );

  test('location error falls back and flags isFallback', () async {
    final c = _container(_FakeGateway(() async => throw StateError('boom')));
    final loc = await _readLocation(c);
    expect(loc.point, kFallbackLocation);
    expect(loc.isFallback, isTrue);
  });

  test(
    'location granted returns the real point with isFallback false',
    () async {
      const p = LatLng(42.36, -71.06);
      final c = _container(_FakeGateway(() async => p));
      final loc = await _readLocation(c);
      expect(loc.point, p);
      expect(loc.isFallback, isFalse);
    },
  );

  test('location timeout falls back and flags isFallback', () async {
    final c = _container(
      _FakeGateway(() => Completer<LatLng?>().future),
      timeout: const Duration(milliseconds: 20),
    );
    final loc = await _readLocation(c);
    expect(loc.point, kFallbackLocation);
    expect(loc.isFallback, isTrue);
  });

  test(
    'location re-evaluates on re-entry after permission is granted',
    () async {
      LatLng? answer;
      final c = _container(_FakeGateway(() async => answer));
      final sub = c.listen(locationProvider, (_, _) {});
      expect((await c.read(locationProvider.future)).isFallback, isTrue);

      sub.close();
      await c.pump();
      answer = const LatLng(42.36, -71.06);
      final again = await _readLocation(c);
      expect(again.isFallback, isFalse);
      expect(again.point, answer);
    },
  );

  group('scanApiProvider', () {
    late RuleBook rules;
    late Uint8List jpeg;

    setUpAll(() {
      rules = RuleBook.fromJson(
        File('assets/disposal_rules.json').readAsStringSync(),
      );
      jpeg = Uint8List.fromList(
        img.encodeJpg(img.Image(width: 32, height: 24), quality: 90),
      );
    });

    ProviderContainer build(AppConfig config, http.Client client) {
      final c = ProviderContainer(
        overrides: [
          appConfigProvider.overrideWithValue(config),
          httpClientProvider.overrideWithValue(client),
          ruleBookProvider.overrideWith((ref) => rules),
          scanCacheProvider.overrideWithValue(InMemoryScanCache()),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test(
      'empty config builds and identify returns offline, not a throw',
      () async {
        // Mimics dart:io HttpClient, which throws ArgumentError on a host-less Uri.
        final client = http_testing.MockClient((req) async {
          if (!req.url.hasAuthority) throw ArgumentError('No host specified');
          return http.Response('{}', 200);
        });
        final c = build(
          const AppConfig(supabaseUrl: '', supabaseAnonKey: ''),
          client,
        );
        final api = await c.read(scanApiProvider.future);
        final out = await api.identify(jpeg);
        expect(out.result, isNull);
        expect(out.failure, ScanFailure.offline);
      },
    );

    test('recipes post to the sibling /functions/v1/recipes endpoint', () async {
      Uri? seen;
      final client = http_testing.MockClient((req) async {
        seen = req.url;
        return http.Response('nope', 500);
      });
      final c = build(
        const AppConfig(
          supabaseUrl: 'https://abc.supabase.co/',
          supabaseAnonKey: 'k',
        ),
        client,
      );
      final api = await c.read(scanApiProvider.future);
      expect(await api.recipes('Bananas', 2), isEmpty);
      expect(seen.toString(), 'https://abc.supabase.co/functions/v1/recipes');
    });

    test(
      'trailing slash on SUPABASE_URL is stripped from the endpoint',
      () async {
        Uri? seen;
        final client = http_testing.MockClient((req) async {
          seen = req.url;
          return http.Response('nope', 500);
        });
        final c = build(
          const AppConfig(
            supabaseUrl: 'https://abc.supabase.co//',
            supabaseAnonKey: 'k',
          ),
          client,
        );
        final api = await c.read(scanApiProvider.future);
        await api.identify(jpeg);
        expect(
          seen.toString(),
          'https://abc.supabase.co/functions/v1/identify',
        );
      },
    );
  });
}
