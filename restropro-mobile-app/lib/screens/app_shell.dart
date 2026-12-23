import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../l10n/l10n.dart';
import '../providers/app_providers.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icon.dart';
import '../widgets/common.dart';

/// Bottom navigation, with the cart above it whenever it holds something.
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
      bottomNavigationBar: ColoredBox(
        color: Colors.white,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!cart.isEmpty && shell.currentIndex < 2)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 648),
                    child: Material(
                      color: brand,
                      borderRadius: BorderRadius.circular(AppTheme.radius),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => context.push('/checkout'),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                          child: DefaultTextStyle.merge(
                            style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
                            child: Row(
                              children: [
                                const AppIcon(Solar.cart, color: Colors.white),
                                const SizedBox(width: 10),
                                Expanded(child: Text(tr('View order ({n})', {'n': cart.totalCount}))),
                                Text(money(cart.subtotal)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              Row(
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
            ],
          ),
        ),
      ),
    );
  }
}
