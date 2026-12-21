import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/models.dart';
import 'features/auth/login_screen.dart';
import 'features/give/give_screen.dart';
import 'features/give/list_item_screen.dart';
import 'features/impact/impact_screen.dart';
import 'features/result/result_args.dart';
import 'features/result/result_screen.dart';
import 'data/settings_repo.dart';
import 'features/scan/scan_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/splash/splash_screen.dart';
import 'features/toss/toss_screen.dart';
import 'features/use/use_screen.dart';
import 'providers.dart';
import 'theme/app_theme.dart';
import 'widgets/pebble_tab_bar.dart';

/// Builds the app router. Tests build their own with a different
/// [initialLocation] / [initialExtra].
///
/// [isSignedIn] lets the router keep signed-in people off `/login` (they only
/// see it again after signing out). The real app starts at `/splash`, see
/// [initialRouteProvider]; everything else starts on `/scan`.
GoRouter buildRouter({
  String initialLocation = '/scan',
  Object? initialExtra,
  bool Function()? isSignedIn,
}) {
  final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');
  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: initialLocation,
    initialExtra: initialExtra,
    redirect: (context, state) {
      if (state.uri.path == '/login' && (isSignedIn?.call() ?? false)) {
        return '/scan';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/splash',
        builder: (context, state) => const _SplashRoute(),
      ),
      GoRoute(
        path: '/login',
        builder: (context, state) => LoginScreen(
          fromSettings: state.uri.queryParameters['from'] == 'settings',
        ),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            AppShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/scan',
                builder: (context, state) => const ScanScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/impact',
                builder: (context, state) => const ImpactScreen(),
              ),
            ],
          ),
        ],
      ),
      // Full-screen routes: no tab bar.
      GoRoute(
        path: '/settings',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const SettingsScreen(),
      ),
      GoRoute(
        path: '/result',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => ResultScreen(
          args: state.extra is ResultArgs
              ? state.extra as ResultArgs
              : const ResultArgs(),
        ),
      ),
      GoRoute(
        path: '/toss',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) =>
            TossScreen(ruleId: state.uri.queryParameters['rule'] ?? ''),
      ),
      GoRoute(
        path: '/give',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => state.extra is ScanResult
            ? GiveScreen(scan: state.extra as ScanResult)
            : const _PlaceholderPage(title: 'Give'),
        routes: [
          GoRoute(
            path: 'list',
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) => state.extra is ScanResult
                ? ListItemScreen(scan: state.extra as ScanResult)
                : const _PlaceholderPage(title: 'List an item'),
          ),
        ],
      ),
      GoRoute(
        path: '/use',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => state.extra is ScanResult
            ? UseScreen(scan: state.extra as ScanResult)
            : const _PlaceholderPage(title: 'Use'),
      ),
    ],
  );
}

/// Where the app opens. Tests keep `/scan`; main() overrides it with `/splash`.
final initialRouteProvider = Provider<String>((ref) => '/scan');

final routerProvider = Provider<GoRouter>((ref) {
  final router = buildRouter(
    initialLocation: ref.read(initialRouteProvider),
    isSignedIn: () => ref.read(authRepoProvider).currentUser != null,
  );
  ref.onDispose(router.dispose);
  return router;
});

/// Applies the user's text-size and reduce-motion settings on top of the
/// platform's MediaQuery.
MediaQueryData applyAccessibilitySettings(
  MediaQueryData data,
  AppSettings settings,
) {
  var out = data;
  final factor = settings.textScale.factor;
  if (factor != 1.0) {
    out = out.copyWith(
      textScaler: TextScaler.linear(data.textScaler.scale(1.0) * factor),
    );
  }
  switch (settings.reduceMotion) {
    case ReduceMotion.system:
      break;
    case ReduceMotion.on:
      out = out.copyWith(disableAnimations: true);
    case ReduceMotion.off:
      out = out.copyWith(disableAnimations: false);
  }
  return out;
}

class SecondLookApp extends ConsumerWidget {
  const SecondLookApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      title: 'Second Look',
      theme: buildTheme(),
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) => Consumer(
        builder: (context, ref, _) => MediaQuery(
          data: applyAccessibilitySettings(
            MediaQuery.of(context),
            ref.watch(settingsProvider),
          ),
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    );
  }
}

/// Tab shell: the active branch fills the screen and the floating pill tab
/// bar sits over it. Branch screens see the bar's height added to their
/// MediaQuery bottom padding, so SafeArea and default list padding already
/// leave room for it.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  static const Key scanTabKey = ValueKey('tab-scan');
  static const Key impactTabKey = ValueKey('tab-impact');

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final inset = PebbleFloatingTabBar.clearance;
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          Positioned.fill(
            child: MediaQuery(
              data: mq.copyWith(
                padding: mq.padding.copyWith(bottom: mq.padding.bottom + inset),
              ),
              child: navigationShell,
            ),
          ),
          Positioned(
            left: 50,
            right: 50,
            bottom: mq.padding.bottom + PebbleFloatingTabBar.bottomGap,
            child: PebbleFloatingTabBar(
              currentIndex: navigationShell.currentIndex,
              onTap: (index) => navigationShell.goBranch(
                index,
                initialLocation: index == navigationShell.currentIndex,
              ),
              items: const [
                PebbleTabItem(
                  key: scanTabKey,
                  label: 'Scan',
                  icon: Icons.photo_camera_outlined,
                  selectedIcon: Icons.photo_camera_rounded,
                ),
                PebbleTabItem(
                  key: impactTabKey,
                  label: 'My impact',
                  icon: Icons.eco_outlined,
                  selectedIcon: Icons.eco_rounded,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// After the splash: first run (or after sign out) goes to the login screen,
/// anyone who already signed in or chose guest goes straight to Scan.
class _SplashRoute extends ConsumerWidget {
  const _SplashRoute();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SplashScreen(
      onFinished: () {
        if (!context.mounted) return;
        final chosen =
            ref.read(onboardedProvider) ||
            ref.read(authRepoProvider).currentUser != null;
        context.go(chosen ? '/scan' : '/login');
      },
    );
  }
}

class _PlaceholderPage extends StatelessWidget {
  const _PlaceholderPage({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Scaffold(body: Center(child: Text('$title screen')));
  }
}
