import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'config/brand_config.dart';
import 'models/order_models.dart';
import 'providers/app_providers.dart';
import 'screens/address_picker_screen.dart';
import 'screens/app_shell.dart';
import 'screens/checkout_screen.dart';
import 'screens/home_screen.dart';
import 'screens/menu_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/order_tracking_screen.dart';
import 'screens/payment_khqr_screen.dart';
import 'screens/splash_screen.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp();
  } catch (_) {
    // Allows local development before Firebase google-services.json / GoogleService-Info.plist is added
  }
  runApp(const ProviderScope(child: BongPosCustomerApp()));
}

final _rootKey = GlobalKey<NavigatorState>();

final _router = GoRouter(
  navigatorKey: _rootKey,
  initialLocation: '/splash',
  routes: [
    GoRoute(path: '/splash', builder: (_, __) => const SplashScreen()),
    GoRoute(path: '/onboarding', builder: (_, __) => const OnboardingScreen()),
    StatefulShellRoute.indexedStack(
      builder: (_, __, shell) => AppShell(shell: shell),
      branches: [
        StatefulShellBranch(routes: [GoRoute(path: '/', builder: (_, __) => const HomeScreen())]),
        StatefulShellBranch(routes: [GoRoute(path: '/menu', builder: (_, __) => const MenuScreen())]),
        StatefulShellBranch(routes: [
          GoRoute(
            path: '/orders',
            builder: (_, __) => const OrdersTab(),
            routes: [
              GoRoute(
                path: ':id',
                parentNavigatorKey: _rootKey,
                builder: (_, state) => OrderTrackingScreen(
                  orderId: int.tryParse(state.pathParameters['id'] ?? '0') ?? 0,
                ),
              ),
            ],
          ),
        ]),
        StatefulShellBranch(routes: [GoRoute(path: '/account', builder: (_, __) => const AccountScreen())]),
      ],
    ),
    GoRoute(path: '/address-picker', builder: (_, __) => const AddressPickerScreen()),
    GoRoute(path: '/checkout', builder: (_, __) => const CheckoutScreen()),
    GoRoute(
      path: '/payment/:id',
      builder: (_, state) => PaymentKhqrScreen(
        orderId: int.tryParse(state.pathParameters['id'] ?? '0') ?? 0,
        initialSession: state.extra is PaymentSession ? state.extra as PaymentSession : null,
      ),
    ),
  ],
);

class BongPosCustomerApp extends ConsumerWidget {
  const BongPosCustomerApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final storeAsync = ref.watch(storeInitProvider);
    final seedColor = storeAsync.maybeWhen(
      data: (d) => BrandConfig.parseColor(d.store.brandPrimaryColor, fallback: BrandConfig.defaultPrimaryColor),
      orElse: () => BrandConfig.defaultPrimaryColor,
    );

    return MaterialApp.router(
      title: BrandConfig.appName,
      debugShowCheckedModeBanner: false,
      routerConfig: _router,
      theme: AppTheme.build(seedColor),
    );
  }
}
