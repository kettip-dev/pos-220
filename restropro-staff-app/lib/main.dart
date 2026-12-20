import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/app_config.dart';
import 'core/staff_api.dart';
import 'screens/home_shell.dart';
import 'screens/login_screen.dart';
import 'screens/mode_picker_screen.dart';
import 'state/pos_data.dart';
import 'state/pos_layout.dart';
import 'state/session.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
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
          colorScheme: ColorScheme.fromSeed(seedColor: brand, primary: brand),
          scaffoldBackgroundColor: const Color(0xFFF6F7F9),
          appBarTheme:
              const AppBarTheme(centerTitle: false, scrolledUnderElevation: 0),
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
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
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
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!s.isSignedIn) return const LoginScreen();
    if (s.mode == null) return const ModePickerScreen();
    return HomeShell(key: ValueKey(s.mode), mode: s.mode!);
  }
}
