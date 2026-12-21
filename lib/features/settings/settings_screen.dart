import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import '../../widgets/widgets.dart';
import 'settings_sections.dart';

/// Settings: one scrolling page of grouped cards. Every control is bound to
/// `settingsProvider`, so changes apply (and persist) immediately.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const PebbleScaffold(
      title: 'Settings',
      subtitle: 'Everything saves as you go.',
      showBack: true,
      padding: EdgeInsets.fromLTRB(Tokens.pagePad, 0, Tokens.pagePad, 32),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AccountSection(),
          ScanningSection(),
          LocationSection(),
          UnitsSection(),
          AppearanceSection(),
          ContentSection(),
          PrivacySection(),
          AboutSection(),
        ],
      ),
    );
  }
}
