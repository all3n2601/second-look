import 'dart:io';

import 'package:flutter/services.dart';

/// `flutter test` does not load pubspec fonts, so register the bundled
/// variable fonts by hand (same files the app ships).
Future<void> loadAppFonts() async {
  const fonts = {
    'PublicSans': 'assets/fonts/PublicSans-VF.ttf',
    'BigShoulders': 'assets/fonts/BigShouldersDisplay-VF.ttf',
  };
  for (final e in fonts.entries) {
    final loader = FontLoader(e.key)
      ..addFont(Future.value(ByteData.sublistView(File(e.value).readAsBytesSync())));
    await loader.load();
  }
}
