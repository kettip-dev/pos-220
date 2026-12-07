import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'config/brand_config.dart';
import 'models/order_models.dart';
import 'providers/app_providers.dart';
import 'screens/address_picker_screen.dart';
import 'screens/checkout_screen.dart';
import 'screens/menu_screen.dart';
import 'screens/order_tracking_screen.dart';
import 'screens/payment_khqr_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp();
  } catch (_) {
    // Allows local development before Firebase google-services.json / GoogleService-Info.plist is added
  }
  runApp(const ProviderScope(child: BongPosCustomerApp()));
}

final _router = GoRouter(
  routes: [
    GoRoute(path: '/', builder: (_, __) => const MenuScreen()),
    GoRoute(path: '/address-picker', builder: (_, __) => const AddressPickerScreen()),
    GoRoute(path: '/checkout', builder: (_, __) => const CheckoutScreen()),
    GoRoute(path: '/orders', builder: (_, __) => const OrderListScreen()),
    GoRoute(
      path: '/orders/:id',
      builder: (_, state) => OrderTrackingScreen(
        orderId: int.tryParse(state.pathParameters['id'] ?? '0') ?? 0,
      ),
    ),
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
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: seedColor),
        scaffoldBackgroundColor: const Color(0xFFF8F9FA),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          elevation: 0,
        ),
      ),
    );
  }
}
