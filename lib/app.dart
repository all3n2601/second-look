import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/models.dart';
import 'features/give/give_screen.dart';
import 'features/give/list_item_screen.dart';
import 'features/impact/impact_screen.dart';
import 'features/result/result_args.dart';
import 'features/result/result_screen.dart';
import 'features/scan/scan_screen.dart';
import 'features/toss/toss_screen.dart';
import 'features/use/use_screen.dart';
import 'theme/app_theme.dart';

/// Builds the app router. Tests build their own with a different
/// [initialLocation] / [initialExtra].
GoRouter buildRouter({String initialLocation = '/scan', Object? initialExtra}) {
  final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');
  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: initialLocation,
    initialExtra: initialExtra,
    routes: [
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
      // Full-screen routes: no bottom navigation. Tasks 9-13 replace the
      // placeholder pages.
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

final routerProvider = Provider<GoRouter>((ref) {
  final router = buildRouter();
  ref.onDispose(router.dispose);
  return router;
});

class SecondLookApp extends ConsumerWidget {
  const SecondLookApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'Second Look',
      theme: buildTheme(),
      routerConfig: ref.watch(routerProvider),
    );
  }
}

class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Dark under the camera (Scan tab, camera showing); light everywhere else.
    final dark =
        navigationShell.currentIndex == 0 && ref.watch(cameraBackdropProvider);
    final theme = Theme.of(context);
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: Theme(
        data: dark
            ? theme.copyWith(navigationBarTheme: cameraNavTheme())
            : theme,
        child: NavigationBar(
          selectedIndex: navigationShell.currentIndex,
          onDestinationSelected: (index) => navigationShell.goBranch(
            index,
            initialLocation: index == navigationShell.currentIndex,
          ),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.camera_alt_outlined),
              selectedIcon: Icon(Icons.camera_alt),
              label: 'Scan',
            ),
            NavigationDestination(
              icon: Icon(Icons.insights_outlined),
              selectedIcon: Icon(Icons.insights),
              label: 'Impact',
            ),
          ],
        ),
      ),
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
