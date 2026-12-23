import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config/brand_config.dart';
import '../l10n/l10n.dart';
import '../models/store_models.dart';
import '../providers/app_providers.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icon.dart';
import '../widgets/common.dart';
import '../widgets/language_switch.dart';

double? distanceKm(LatLng? from, Branch b) => from == null || b.lat == null || b.lng == null
    ? null
    : const Distance().as(LengthUnit.Meter, from, LatLng(b.lat!, b.lng!)) / 1000;

/// Switch branch, asking first when that empties the cart.
Future<bool> switchBranch(BuildContext context, WidgetRef ref, String code) async {
  final current = ref.read(branchProvider);
  if (code == current) return true;
  if (current != null && !ref.read(cartProvider).isEmpty) {
    final ok = await confirm(
      context,
      title: tr('Change branch?'),
      body: tr('Each branch has its own menu, so your current order will be cleared.'),
      action: tr('Change branch'),
    );
    if (!ok) return false;
    ref.read(cartProvider.notifier).clear();
  }
  ref.read(branchProvider.notifier).select(code);
  return true;
}

/// Pick where to order from. Also the first screen of a new install.
class BranchesScreen extends ConsumerStatefulWidget {
  const BranchesScreen({super.key, this.firstRun = false});
  final bool firstRun;

  @override
  ConsumerState<BranchesScreen> createState() => _BranchesScreenState();
}

class _BranchesScreenState extends ConsumerState<BranchesScreen> {
  String _query = '';
  bool _locating = false;

  Future<void> _locate() async {
    setState(() => _locating = true);
    final ok = await ref.read(locationProvider.notifier).locate();
    if (!mounted) return;
    setState(() => _locating = false);
    if (!ok) showMessage(context, tr('Turn on location for this app to see the nearest branch.'));
  }

  Future<void> _choose(Branch b) async {
    if (!await switchBranch(context, ref, b.storeCode) || !mounted) return;
    widget.firstRun ? context.go('/') : context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final branches = ref.watch(branchesProvider);
    final here = ref.watch(locationProvider);

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.firstRun,
        title: Text(widget.firstRun ? BrandConfig.appName : tr('Branches')),
        actions: const [LanguageSwitch(), SizedBox(width: 12)],
      ),
      body: branches.when(
        skipLoadingOnRefresh: true,
        loading: () => const Loading(),
        error: (e, _) => MessageView.error(e, () => ref.invalidate(branchesProvider)),
        data: (all) {
          final q = _query.trim().toLowerCase();
          final list = all.where((b) => '${b.name} ${b.address}'.toLowerCase().contains(q)).toList();
          if (here != null) {
            list.sort((a, b) => (distanceKm(here, a) ?? 1e9).compareTo(distanceKm(here, b) ?? 1e9));
          }
          return RefreshIndicator(
            onRefresh: () => ref.refresh(branchesProvider.future),
            child: ContentWidth(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                children: [
                  if (widget.firstRun) ...[
                    Text(tr('Where would you like to order from?'),
                        style: const TextStyle(fontSize: 26, height: 1.25, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 16),
                  ],
                  if (all.length > 5) ...[
                    TextField(
                      onChanged: (v) => setState(() => _query = v),
                      decoration: InputDecoration(
                        hintText: tr('Search branch or street'),
                        prefixIcon: const Padding(
                            padding: EdgeInsets.all(12), child: AppIcon(Solar.search, color: AppTheme.muted)),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (here == null && all.length > 1)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        style: TextButton.styleFrom(padding: const EdgeInsets.only(right: 12)),
                        onPressed: _locating ? null : _locate,
                        icon: _locating
                            ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
                            : const AppIcon(Solar.target, size: 22),
                        label: Text(tr('Show the nearest first')),
                      ),
                    ),
                  for (final b in list)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: _BranchCard(
                        branch: b,
                        km: distanceKm(here, b),
                        selected: b.storeCode == ref.watch(branchProvider),
                        onTap: () => _choose(b),
                      ),
                    ),
                  if (list.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 40),
                      child: Text(tr('No branch matches your search.'),
                          textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.muted)),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _BranchCard extends StatelessWidget {
  const _BranchCard({required this.branch, required this.km, required this.selected, required this.onTap});
  final Branch branch;
  final double? km;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final brand = Theme.of(context).colorScheme.primary;
    final b = branch;
    final hours = b.hoursToday;
    return Panel(
      onTap: onTap,
      color: selected ? AppTheme.tint(brand) : AppTheme.fill,
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(b.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
              if (selected) AppIcon(Solar.check, color: brand),
              const SizedBox(width: 8),
            ],
          ),
          if (b.address.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2, right: 8),
              child: Text(b.address, style: const TextStyle(fontSize: 14.5, height: 1.4, color: AppTheme.muted)),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [
              OpenLabel(open: b.isOpenNow, paused: b.isPaused, hours: hours),
              if (km != null)
                Text(tr('{km} km away', {'km': km!.toStringAsFixed(1)}),
                    style: const TextStyle(fontSize: 14.5, color: AppTheme.muted)),
              Text(
                [if (b.pickupEnabled) tr('Pickup'), if (b.deliveryEnabled) tr('Delivery')].join(', '),
                style: const TextStyle(fontSize: 14.5, color: AppTheme.muted),
              ),
            ],
          ),
          Transform.translate(
            offset: const Offset(-12, 0),
            child: Row(
              children: [
                if (b.phone.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => launchUrl(Uri(scheme: 'tel', path: b.phone)),
                    icon: const AppIcon(Solar.phone, size: 20),
                    label: Text(tr('Call')),
                  ),
                if (b.lat != null && b.lng != null)
                  TextButton.icon(
                    onPressed: () => launchUrl(
                      Uri.https('www.google.com', '/maps/dir/', {'api': '1', 'destination': '${b.lat},${b.lng}'}),
                      mode: LaunchMode.externalApplication,
                    ),
                    icon: const AppIcon(Solar.route, size: 20),
                    label: Text(tr('Directions')),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "Open, 08:00 – 22:00" / "Closed" / "Paused".
class OpenLabel extends StatelessWidget {
  const OpenLabel({super.key, required this.open, required this.paused, required this.hours, this.size = 14.5});
  final bool open;
  final bool paused;
  final String? hours;
  final double size;

  @override
  Widget build(BuildContext context) {
    final (text, color) = paused
        ? (tr('Busy, not taking orders'), AppTheme.warning)
        : open
            ? (tr('Open'), Theme.of(context).colorScheme.primary)
            : (tr('Closed now'), AppTheme.danger);
    return Text.rich(
      TextSpan(
        text: text,
        style: TextStyle(fontSize: size, fontWeight: FontWeight.w600, color: color),
        children: [
          if (!paused && hours != null)
            TextSpan(
                text: '  $hours', style: const TextStyle(fontWeight: FontWeight.w400, color: AppTheme.muted)),
        ],
      ),
      overflow: TextOverflow.ellipsis,
    );
  }
}
