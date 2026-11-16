import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:second_look/bootstrap.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('portrait only', () {
    test('iOS Info.plist lists only portrait (iPhone and iPad)', () {
      final plist = File('ios/Runner/Info.plist').readAsStringSync();
      final blocks = RegExp(
        r'<key>UISupportedInterfaceOrientations(?:~ipad)?</key>\s*<array>(.*?)</array>',
        dotAll: true,
      ).allMatches(plist).toList();
      expect(blocks, hasLength(2), reason: 'iPhone and iPad keys');
      for (final b in blocks) {
        final entries = RegExp(r'<string>(.*?)</string>')
            .allMatches(b.group(1)!)
            .map((m) => m.group(1))
            .toList();
        expect(entries, ['UIInterfaceOrientationPortrait']);
      }
    });

    test('Android main activity is locked to portrait', () {
      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('android:screenOrientation="portrait"'));
    });

    test('lockPortrait asks the system for portraitUp only', () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        calls.add(call);
        return null;
      });
      addTearDown(() => TestDefaultBinaryMessengerBinding
          .instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));

      await lockPortrait();

      final call = calls.singleWhere(
        (c) => c.method == 'SystemChrome.setPreferredOrientations',
      );
      expect(call.arguments, ['DeviceOrientation.portraitUp']);
    });
  });

  group('initSupabaseSafely', () {
    test('does nothing without a url and key', () async {
      var called = 0;
      final ok = await initSupabaseSafely('', '', initialize: (u, k) async {
        called++;
      });
      expect(ok, isFalse);
      expect(called, 0);
    });

    test('initializes when both are set', () async {
      String? url;
      String? key;
      final ok = await initSupabaseSafely('https://x.supabase.co', 'k',
          initialize: (u, k) async {
        url = u;
        key = k;
      });
      expect(ok, isTrue);
      expect([url, key], ['https://x.supabase.co', 'k']);
    });

    test('trailing slashes are trimmed before initialize', () async {
      final urls = <String>[];
      for (final raw in [
        'https://x.supabase.co/',
        'https://x.supabase.co//',
        'http://127.0.0.1:54321/',
        'https://x.supabase.co',
      ]) {
        await initSupabaseSafely(raw, 'k', initialize: (u, k) async {
          urls.add(u);
        });
      }
      expect(urls, [
        'https://x.supabase.co',
        'https://x.supabase.co',
        'http://127.0.0.1:54321',
        'https://x.supabase.co',
      ]);
    });

    test('a failing initialize (malformed url) does not throw', () async {
      final ok = await initSupabaseSafely('not a url', 'k',
          initialize: (u, k) async => throw const FormatException('bad url'));
      expect(ok, isFalse);
    });
  });
}
