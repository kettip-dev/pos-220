import 'package:flutter/material.dart';
import 'widgets/loading.dart';
import 'state/alerts.dart';
import 'l10n/l10n.dart';
import 'package:provider/provider.dart';

import 'core/app_config.dart';
import 'core/staff_api.dart';
import 'screens/home_shell.dart';
import 'screens/kitchen_screen.dart';
import 'screens/login_screen.dart';
import 'screens/lock_screen.dart';
import 'screens/mode_picker_screen.dart';
import 'state/pos_data.dart';
import 'state/pos_layout.dart';
import 'state/session.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppLang.load();
  await AlertWatcher.loadPrefs();
  final session = Session()..restore();
  runApp(StaffApp(session: session));
}

class StaffApp extends StatelessWidget {
  const StaffApp({super.key, required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) {
    final brand = AppConfig.primaryColor;
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: session),
        Provider(create: (_) => StaffApi(session.api)),
        ChangeNotifierProvider(create: (_) => PosData(session.api)),
        ChangeNotifierProvider(create: (_) => PosLayout()..load()),
      ],
      child: MaterialApp(
        title: AppConfig.appName,
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          // Plain white surfaces everywhere; thin grey lines separate areas.
          colorScheme: ColorScheme.fromSeed(
            seedColor: brand,
            primary: brand,
            surface: Colors.white,
          ).copyWith(
            surfaceContainerLowest: Colors.white,
            surfaceContainerLow: Colors.white,
            surfaceContainer: Colors.white,
            surfaceContainerHigh: Colors.white,
            surfaceContainerHighest: const Color(0xFFF1F5F9),
            surfaceTint: Colors.transparent,
          ),
          scaffoldBackgroundColor: Colors.white,
          dividerColor: const Color(0xFFE5E7EB),
          appBarTheme: const AppBarTheme(
              centerTitle: false,
              scrolledUnderElevation: 0,
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
              shape: Border(bottom: BorderSide(color: Color(0xFFE5E7EB)))),
          navigationBarTheme: const NavigationBarThemeData(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent),
          bottomSheetTheme: const BottomSheetThemeData(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent),
          dialogTheme: const DialogThemeData(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent),
          filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(
              minimumSize: const Size(48, 52),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
              textStyle:
                  const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
            ),
          ),
          cardTheme: CardThemeData(
            elevation: 0,
            color: Colors.white,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: Color(0xFFE5E7EB))),
          ),
        ),
        home: const _Root(),
      ),
    );
  }
}

class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    if (!s.ready) {
      return const Scaffold(body: BrandLoader());
    }
    final picker = s.profiles.isNotEmpty && !s.wantPassword;
    if (picker && (s.locked || !s.isSignedIn)) return const LockScreen();
    if (!s.isSignedIn) return const LoginScreen();
    if (s.mode == null) return const ModePickerScreen();
    lastStaffTouch = DateTime.now();
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => lastStaffTouch = DateTime.now(),
      child: s.mode == StaffMode.kitchen
          ? KitchenScreen(key: ValueKey('${s.username}-kitchen'))
          : HomeShell(key: ValueKey('${s.username}-${s.mode}'), mode: s.mode!),
    );
  }
}
