import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Android launcher label is "Second Look"', () {
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android:label="Second Look"'));
  });

  test('iOS display name is "Second Look"', () {
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    expect(
      plist,
      contains('<key>CFBundleDisplayName</key>\n\t<string>Second Look</string>'),
    );
  });

  test('icon source is a 1024 px PNG', () {
    final bytes = File('assets/icon/icon.png').readAsBytesSync();
    expect(bytes.sublist(1, 4), 'PNG'.codeUnits);
    final data = ByteData.sublistView(bytes);
    expect(data.getUint32(16), 1024);
    expect(data.getUint32(20), 1024);
  });
}
