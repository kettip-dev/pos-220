import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../config/brand_config.dart';
import '../providers/app_providers.dart';
import '../services/prefs.dart';
import '../widgets/common.dart';

/// Brand-colored logo screen shown while the store catalog loads.
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    final results = await Future.wait<Object?>([
      Future.delayed(const Duration(milliseconds: 1400)),
      ref.read(storeInitProvider.future).then<Object?>((v) => v).catchError((_) => null),
      AppPrefs.onboardingSeen(),
    ]);
    if (!mounted) return;
    final seen = results[2] == true;
    context.go(seen ? '/' : '/onboarding');
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(storeInitProvider).valueOrNull?.store;
    final brand = Theme.of(context).colorScheme.primary;
    final name = store?.name ?? BrandConfig.appName;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: brand,
        body: Center(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOutCubic,
            builder: (_, t, child) => Opacity(
              opacity: t,
              child: Transform.translate(offset: Offset(0, 16 * (1 - t)), child: child),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                BrandMark(name: name, logoUrl: store?.logo, size: 132),
                const SizedBox(height: 28),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Text(
                    BrandConfig.appName.toUpperCase(),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 34,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
