import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'config/brand_config.dart';
import 'l10n/l10n.dart';
import 'models/order_models.dart';
import 'providers/app_providers.dart';
import 'screens/account_screen.dart';
import 'screens/addresses_screen.dart';
import 'screens/app_shell.dart';
import 'screens/branches_screen.dart';
import 'screens/checkout_screen.dart';
import 'screens/home_screen.dart';
import 'screens/menu_screen.dart';
import 'screens/orders_screen.dart';
import 'screens/payment_screen.dart';
import 'screens/points_screen.dart';
import 'screens/promotions_screen.dart';
import 'screens/splash_screen.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppLang.load();
  final prefs = await SharedPreferences.getInstance();
  if (!kIsWeb) {
    try {
      await Firebase.initializeApp();
    } catch (_) {
      // No Firebase files in this build: the app works without push messages.
    }
  }
  runApp(ProviderScope(
    overrides: [prefsProvider.overrideWithValue(prefs)],
    child: const CustomerApp(),
  ));
}

final _rootKey = GlobalKey<NavigatorState>();

int _id(GoRouterState s) => int.tryParse(s.pathParameters['id'] ?? '') ?? 0;
String _store(GoRouterState s) => s.uri.queryParameters['store'] ?? BrandConfig.storeCode;

final _router = GoRouter(
  navigatorKey: _rootKey,
  initialLocation: '/splash',
  routes: [
    GoRoute(path: '/splash', builder: (_, __) => const SplashScreen()),
    GoRoute(path: '/welcome', builder: (_, __) => const BranchesScreen(firstRun: true)),
    StatefulShellRoute.indexedStack(
      builder: (_, __, shell) => AppShell(shell: shell),
      branches: [
        StatefulShellBranch(routes: [GoRoute(path: '/', builder: (_, __) => const HomeScreen())]),
        StatefulShellBranch(routes: [GoRoute(path: '/menu', builder: (_, __) => const MenuScreen())]),
        StatefulShellBranch(routes: [GoRoute(path: '/orders', builder: (_, __) => const OrdersScreen())]),
        StatefulShellBranch(routes: [GoRoute(path: '/account', builder: (_, __) => const AccountScreen())]),
      ],
    ),
    GoRoute(path: '/branches', builder: (_, __) => const BranchesScreen()),
    GoRoute(path: '/points', builder: (_, __) => const PointsScreen()),
    GoRoute(path: '/promotions', builder: (_, __) => const PromotionsScreen()),
    GoRoute(path: '/favourites', builder: (_, __) => const FavouritesScreen()),
    GoRoute(path: '/checkout', builder: (_, __) => const CheckoutScreen()),
    GoRoute(
      path: '/addresses',
      builder: (_, s) => AddressesScreen(pick: s.uri.queryParameters['pick'] == '1'),
    ),
    GoRoute(path: '/orders/:id', builder: (_, s) => OrderScreen(orderId: _id(s), store: _store(s))),
    GoRoute(
      path: '/payment/:id',
      builder: (_, s) => PaymentScreen(
        orderId: _id(s),
        store: _store(s),
        session: s.extra is PaymentSession ? s.extra as PaymentSession : null,
      ),
    ),
  ],
);

class CustomerApp extends ConsumerWidget {
  const CustomerApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The restaurant's colour from its settings, once loaded.
    final color = ref.watch(storeInitProvider.select((s) => s.valueOrNull?.store.brandPrimaryColor));
    return MaterialApp.router(
      title: BrandConfig.appName,
      debugShowCheckedModeBanner: false,
      routerConfig: _router,
      theme: AppTheme.build(BrandConfig.parseColor(color, fallback: BrandConfig.defaultPrimaryColor)),
    );
  }
}
