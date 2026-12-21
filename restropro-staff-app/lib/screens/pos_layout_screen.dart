import 'package:flutter/material.dart';
import '../l10n/l10n.dart';
import '../widgets/app_icon.dart';
import 'package:provider/provider.dart';

import '../state/pos_layout.dart';

/// Settings → POS Layout, same options as the web page. Saved on this device.
class PosLayoutScreen extends StatelessWidget {
  const PosLayoutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.watch<PosLayout>();
    final primary = Theme.of(context).colorScheme.primary;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('POS Layout')),
        actions: [
          TextButton(onPressed: l.reset, child: Text(tr('Reset'))),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
            16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          Text(
              tr('Set up how the POS screen looks on this device. Each tablet keeps its own layout.'),
              style: TextStyle(color: Color(0xFF64748B))),
          const SizedBox(height: 14),
          _Section(
            title: tr('Menu item tiles'),
            subtitle: tr(
                'Bigger tiles are faster to hit. Text-only tiles fit more items and are quickest to scan once staff know the menu.'),
            children: [
              Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(tr('TILE SIZE'),
                    style: TextStyle(
                        fontSize: 12,
                        letterSpacing: 1,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF94A3B8))),
              ),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  for (final t in TileSize.values)
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => l.update(tileSize: t),
                        child: Container(
                          height: 46,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: l.tileSize == t
                                ? Colors.white
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                            boxShadow: l.tileSize == t
                                ? const [
                                    BoxShadow(
                                        color: Color(0x14000000), blurRadius: 4)
                                  ]
                                : null,
                          ),
                          child: Text(
                              switch (t) {
                                TileSize.small => 'Small',
                                TileSize.medium => 'Medium',
                                TileSize.large => 'Large',
                              },
                              style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: l.tileSize == t
                                      ? const Color(0xFF0F172A)
                                      : const Color(0xFF64748B))),
                        ),
                      ),
                    ),
                ]),
              ),
              const SizedBox(height: 8),
              _Toggle(
                icon: Icons.image_outlined,
                title: tr('Show item photos'),
                subtitle: tr(
                    'Off: plain tiles coloured by category, more items per screen.'),
                value: l.showImages,
                onChanged: (v) => l.update(showImages: v),
              ),
              _Toggle(
                icon: Icons.attach_money,
                title: tr('Show price'),
                subtitle: tr(
                    'Hide it if staff know prices and you want cleaner tiles.'),
                value: l.showPrice,
                onChanged: (v) => l.update(showPrice: v),
              ),
              _Toggle(
                icon: Icons.sell_outlined,
                title: tr('Show category name'),
                subtitle: tr('Shown under the item name in All.'),
                value: l.showCategory,
                onChanged: (v) => l.update(showCategory: v),
                last: true,
              ),
            ],
          ),
          const SizedBox(height: 14),
          _Section(
            title: tr('Order ticket position'),
            subtitle: tr(
                'Where the order ticket sits next to the menu on a wide screen.'),
            children: [
              Row(children: [
                for (final left in [false, true])
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(right: left ? 0 : 8),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => l.update(ticketLeft: left),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                                color: l.ticketLeft == left
                                    ? primary
                                    : const Color(0xFFE2E8F0),
                                width: l.ticketLeft == left ? 2 : 1),
                          ),
                          child: Row(children: [
                            AppIcon(
                                left
                                    ? Icons.vertical_split
                                    : Icons.vertical_split_outlined,
                                color: l.ticketLeft == left
                                    ? primary
                                    : const Color(0xFF64748B)),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                        left
                                            ? 'Ticket on left'
                                            : 'Ticket on right',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800)),
                                    Text(
                                        left
                                            ? 'Left-handed staff.'
                                            : 'Default. Best for right-handed staff.',
                                        style: const TextStyle(
                                            fontSize: 12,
                                            color: Color(0xFF64748B))),
                                  ]),
                            ),
                          ]),
                        ),
                      ),
                    ),
                  ),
              ]),
            ],
          ),
          const SizedBox(height: 14),
          _Section(
            title: tr('Order ticket'),
            subtitle: tr('Extra tools on the ticket for full-service dining.'),
            children: [
              _Toggle(
                icon: Icons.layers_outlined,
                title: tr('Courses (hold & fire)'),
                subtitle: tr(
                    'Dine-in course bar C1-C4. Later courses wait until you fire them from Orders.'),
                value: l.useCourses,
                onChanged: (v) => l.update(useCourses: v),
                last: true,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(
      {required this.title, required this.subtitle, required this.children});
  final String title;
  final String subtitle;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFE2E8F0))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
        const SizedBox(height: 4),
        Text(subtitle, style: const TextStyle(color: Color(0xFF64748B))),
        const SizedBox(height: 14),
        ...children,
      ]),
    );
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle(
      {required this.icon,
      required this.title,
      required this.subtitle,
      required this.value,
      required this.onChanged,
      this.last = false});
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool last;
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
          border: last
              ? null
              : const Border(bottom: BorderSide(color: Color(0xFFF1F5F9)))),
      child: Row(children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(12)),
          child: AppIcon(icon, color: const Color(0xFF0D9488)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title,
                style:
                    const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            Text(subtitle,
                style: const TextStyle(fontSize: 13, color: Color(0xFF64748B))),
          ]),
        ),
        Switch(value: value, onChanged: onChanged),
      ]),
    );
  }
}
