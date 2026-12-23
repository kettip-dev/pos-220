import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocoding/geocoding.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import '../l10n/l10n.dart';
import '../models/order_models.dart';
import '../providers/app_providers.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icon.dart';
import '../widgets/common.dart';

/// 'Home' alone is already the name of the first tab.
String _labelText(String label) => label == 'Home' ? tr('My home') : tr(label);

/// Saved delivery addresses. With [pick], tapping one delivers there.
class AddressesScreen extends ConsumerWidget {
  const AddressesScreen({super.key, this.pick = false});
  final bool pick;

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final added = await Navigator.of(context)
        .push<CustomerAddress>(MaterialPageRoute(builder: (_) => const AddAddressScreen()));
    if (added == null || !context.mounted) return;
    ref.read(cartProvider.notifier).setDeliveryAddress(added);
    if (pick) Navigator.pop(context);
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, CustomerAddress a) async {
    final ok = await confirm(
      context,
      title: tr('Remove this address?'),
      body: a.addressText,
      action: tr('Remove'),
      danger: true,
    );
    if (!ok) return;
    try {
      await ref.read(apiClientProvider).deleteAddress(a.id!);
      if (ref.read(cartProvider).deliveryAddress?.id == a.id) {
        ref.read(cartProvider.notifier).setDeliveryAddress(null);
      }
      ref.invalidate(customerAddressesProvider);
    } catch (e) {
      if (context.mounted) showMessage(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = Theme.of(context).colorScheme.primary;
    final current = ref.watch(cartProvider).deliveryAddress;
    return Scaffold(
      appBar: AppBar(title: Text(pick ? tr('Deliver to') : tr('Delivery addresses'))),
      body: ref.watch(customerAddressesProvider).when(
            skipLoadingOnRefresh: true,
            loading: () => const Loading(),
            error: (e, _) => MessageView.error(e, () => ref.invalidate(customerAddressesProvider)),
            data: (saved) {
              // Added before signing in, so only on this phone.
              final list = [
                if (current != null && !saved.any((a) => a.id == current.id)) current,
                ...saved,
              ];
              if (list.isEmpty) {
                return MessageView(
                  icon: Solar.pin,
                  title: tr('No address yet'),
                  body: tr('Add where you want your food delivered.'),
                  action: tr('Add address'),
                  onAction: () => _add(context, ref),
                );
              }
              return ContentWidth(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                  children: [
                    for (final a in list)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Panel(
                          color: identical(a, current) || a.id != null && a.id == current?.id
                              ? AppTheme.tint(brand)
                              : AppTheme.fill,
                          padding: const EdgeInsets.fromLTRB(16, 12, 6, 12),
                          onTap: pick
                              ? () {
                                  ref.read(cartProvider.notifier).setDeliveryAddress(a);
                                  Navigator.pop(context);
                                }
                              : null,
                          child: Row(
                            children: [
                              AppIcon(Solar.pin, color: brand),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(_labelText(a.label), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                                    Text(a.addressText,
                                        style: const TextStyle(fontSize: 15, height: 1.4, color: AppTheme.muted)),
                                    if (a.landmarkNote?.isNotEmpty ?? false)
                                      Text(a.landmarkNote!,
                                          style: const TextStyle(fontSize: 14, color: AppTheme.muted)),
                                  ],
                                ),
                              ),
                              if (a.id != null)
                                IconButton(
                                  tooltip: tr('Remove'),
                                  onPressed: () => _delete(context, ref, a),
                                  icon: const AppIcon(Solar.trash, color: AppTheme.muted),
                                ),
                            ],
                          ),
                        ),
                      ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => _add(context, ref),
                        icon: const AppIcon(Solar.plus),
                        label: Text(tr('Add address')),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
    );
  }
}

/// Move the map under the pin, then describe the place.
class AddAddressScreen extends ConsumerStatefulWidget {
  const AddAddressScreen({super.key});

  @override
  ConsumerState<AddAddressScreen> createState() => _AddAddressScreenState();
}

class _AddAddressScreenState extends ConsumerState<AddAddressScreen> {
  static const _phnomPenh = LatLng(11.5564, 104.9282);

  final _map = MapController();
  final _address = TextEditingController();
  final _landmark = TextEditingController();
  String _label = 'Home';
  late LatLng _pin;
  Timer? _settle;
  bool _typed = false;
  bool _placed = false;
  bool _saving = false;
  bool _locating = false;

  @override
  void initState() {
    super.initState();
    final store = ref.read(storeInitProvider).valueOrNull?.store;
    final here = ref.read(locationProvider);
    _pin = here ??
        (store?.storeLat != null && store?.storeLng != null ? LatLng(store!.storeLat!, store.storeLng!) : _phnomPenh);
    _placed = here != null;
    if (here != null) _describe();
  }

  @override
  void dispose() {
    _settle?.cancel();
    _map.dispose();
    _address.dispose();
    _landmark.dispose();
    super.dispose();
  }

  /// Fill in the street name for the pin, unless the customer typed one.
  Future<void> _describe() async {
    if (_typed || kIsWeb) return;
    try {
      final p = (await placemarkFromCoordinates(_pin.latitude, _pin.longitude)).firstOrNull;
      final text = [p?.street, p?.subLocality, p?.locality].nonNulls.where((s) => s.trim().isNotEmpty).toSet().join(', ');
      if (mounted && !_typed && text.isNotEmpty) setState(() => _address.text = text);
    } catch (_) {
      // No street name here: the customer types it.
    }
  }

  void _moved(MapCamera camera, bool byHand) {
    if (!byHand) return;
    _pin = camera.center;
    if (!_placed) setState(() => _placed = true);
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 600), _describe);
  }

  Future<void> _locate() async {
    setState(() => _locating = true);
    final ok = await ref.read(locationProvider.notifier).locate();
    if (!mounted) return;
    setState(() => _locating = false);
    if (!ok) {
      showMessage(context, tr('Turn on location for this app, or move the map to your place.'));
      return;
    }
    setState(() {
      _pin = ref.read(locationProvider)!;
      _placed = true;
    });
    _map.move(_pin, 17);
    _describe();
  }

  Future<void> _save() async {
    final text = _address.text.trim();
    if (!_placed) return showMessage(context, tr('Move the map so the pin is on your place.'));
    if (text.isEmpty) return showMessage(context, tr('Enter the street and house number.'));
    var address = CustomerAddress(
      label: _label,
      addressText: text,
      landmarkNote: _landmark.text.trim(),
      lat: _pin.latitude,
      lng: _pin.longitude,
      isDefault: true,
    );
    setState(() => _saving = true);
    try {
      if (ref.read(authProvider).isLoggedIn) {
        address = await ref.read(apiClientProvider).createAddress(address);
        ref.invalidate(customerAddressesProvider);
      }
      if (mounted) Navigator.pop(context, address);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showMessage(context, '$e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final brand = Theme.of(context).colorScheme.primary;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Add address'))),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              alignment: Alignment.center,
              children: [
                FlutterMap(
                  mapController: _map,
                  options: MapOptions(
                    initialCenter: _pin,
                    initialZoom: 16,
                    maxZoom: 19,
                    backgroundColor: const Color(0xFFE9EDE9),
                    interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
                    onPositionChanged: _moved,
                  ),
                  children: [
                    TileLayer(
                      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'app.allkh.pos.restropro_mobile_app',
                    ),
                    Align(
                      alignment: Alignment.bottomRight,
                      child: GestureDetector(
                        onTap: () => launchUrl(Uri.https('www.openstreetmap.org', '/copyright')),
                        child: const ColoredBox(
                          color: Colors.white70,
                          child: Padding(
                            padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            child: Text('© OpenStreetMap contributors', style: TextStyle(fontSize: 11)),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                IgnorePointer(
                  child: Padding(
                    // The tip of the pin marks the spot.
                    padding: const EdgeInsets.only(bottom: 44),
                    child: AppIcon(Solar.pin, size: 48, color: brand),
                  ),
                ),
                Positioned(
                  right: 16,
                  top: 16,
                  child: IconButton(
                    tooltip: tr('Use my location'),
                    style: IconButton.styleFrom(backgroundColor: Colors.white, fixedSize: const Size.square(48)),
                    onPressed: _locating ? null : _locate,
                    icon: _locating
                        ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
                        : AppIcon(Solar.target, color: brand),
                  ),
                ),
              ],
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!_placed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(tr('Move the map so the pin is on your place.'),
                          style: const TextStyle(fontSize: 15, color: AppTheme.muted)),
                    ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final l in ['Home', 'Work', 'Other'])
                        ChoicePill(
                          label: _labelText(l),
                          selected: l == _label,
                          onTap: () => setState(() => _label = l),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _address,
                    onChanged: (v) => _typed = v.trim().isNotEmpty,
                    decoration: InputDecoration(hintText: tr('Street and house number')),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _landmark,
                    decoration: InputDecoration(hintText: tr('Floor, gate or landmark (optional)')),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: BottomAction(
        child: PrimaryButton(label: tr('Save address'), busy: _saving, onPressed: _save),
      ),
    );
  }
}
