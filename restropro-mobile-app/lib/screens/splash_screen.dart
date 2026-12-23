import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../config/brand_config.dart';
import '../providers/app_providers.dart';
import '../widgets/common.dart';

/// Decides where to start: the chosen branch, or the branch picker when there
/// is more than one and none is chosen yet.
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    final chosen = ref.read(branchProvider);
    var next = '/';
    try {
      final branches = await ref.read(branchesProvider.future).timeout(const Duration(seconds: 8));
      // A saved branch may have closed or stopped app orders since.
      if (!branches.any((b) => b.storeCode == chosen)) {
        if (branches.length == 1) {
          ref.read(branchProvider.notifier).select(branches.single.storeCode);
        } else {
          next = '/welcome';
        }
      }
    } catch (_) {
      // Offline: Home (or the picker) shows the problem with a retry button.
      if (chosen == null) next = '/welcome';
    }
    if (mounted) context.go(next);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Theme.of(context).colorScheme.primary,
        body: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              BrandMark(name: BrandConfig.appName),
              SizedBox(height: 20),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 32),
                child: Text(
                  BrandConfig.appName,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      );
}
