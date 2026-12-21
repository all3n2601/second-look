import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'bootstrap.dart';
import 'providers.dart';
import 'features/about/about.dart';

const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await lockPortrait();
  registerFontLicenses(rootBundle);
  await initSupabaseSafely(_supabaseUrl, _supabaseAnonKey);
  final settings = await loadInitialSettings();
  final entryChosen = await loadEntryChosen();
  runApp(
    ProviderScope(
      overrides: [
        initialSettingsProvider.overrideWithValue(settings),
        initialEntryChosenProvider.overrideWithValue(entryChosen),
        initialRouteProvider.overrideWithValue('/splash'),
      ],
      child: const SecondLookApp(),
    ),
  );
}
