import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../l10n/l10n.dart';
import '../providers/app_providers.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icon.dart';
import '../widgets/cart_button.dart';

/// Bottom navigation, with the cart button above it whenever it holds something.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = Theme.of(context).colorScheme.primary;
    final cart = ref.watch(cartProvider);
    final tabs = [
      (Solar.home, tr('Home')),
      (Solar.menu, tr('Menu')),
      (Solar.orders, tr('Orders')),
      (Solar.account, tr('Account')),
    ];

    return Scaffold(
      body: shell,
      floatingActionButton: cart.isEmpty || shell.currentIndex > 1 ? null : const CartButton(),
      bottomNavigationBar: ColoredBox(
        color: Colors.white,
        child: SafeArea(
          top: false,
          child: Row(
            children: [
              for (final (i, (icon, label)) in tabs.indexed)
                Expanded(
                  child: Semantics(
                    selected: shell.currentIndex == i,
                    button: true,
                    child: InkResponse(
                      radius: 40,
                      onTap: () => shell.goBranch(i, initialLocation: i == shell.currentIndex),
                      child: SizedBox(
                        height: 62,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            AppIcon(icon, size: 26, color: shell.currentIndex == i ? brand : AppTheme.muted),
                            const SizedBox(height: 2),
                            Text(
                              label,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: shell.currentIndex == i ? FontWeight.w700 : FontWeight.w500,
                                color: shell.currentIndex == i ? brand : AppTheme.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
