import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../l10n/l10n.dart';
import '../providers/app_providers.dart';
import '../theme/app_theme.dart';
import 'app_icon.dart';
import 'common.dart';

/// Floating button to the cart, with the total and the number of dishes.
class CartButton extends ConsumerWidget {
  const CartButton({super.key});

  /// Room to leave under a list, so the button never covers its last row.
  static const space = 96.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartProvider);
    return Semantics(
      button: true,
      label: tr('View cart, {n} items', {'n': cart.totalCount}),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Material(
            color: Theme.of(context).colorScheme.primary,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => context.push('/checkout'),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                child: ExcludeSemantics(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const AppIcon(Solar.cart, color: Colors.white, size: 26),
                      const SizedBox(width: 10),
                      Text(tr('View cart'), style: _text),
                      const SizedBox(width: 16),
                      Text(riel(cart.subtotal), style: _text),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            right: 0,
            top: -8,
            child: ExcludeSemantics(
              child: Container(
                constraints: const BoxConstraints(minWidth: 26),
                height: 26,
                padding: const EdgeInsets.symmetric(horizontal: 7),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: AppTheme.ink, borderRadius: BorderRadius.circular(13)),
                child: Text('${cart.totalCount}',
                    style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w700)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static const _text = TextStyle(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.w700);
}
