import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../config/brand_config.dart';
import '../models/order_models.dart';
import '../providers/app_providers.dart';

/// Interactive Google Maps pin-drop (Android/iOS) + preset/coordinate fallback (Web without Maps JS key).
class AddressPickerScreen extends ConsumerStatefulWidget {
  const AddressPickerScreen({super.key});

  @override
  ConsumerState<AddressPickerScreen> createState() => _AddressPickerScreenState();
}

class _AddressPickerScreenState extends ConsumerState<AddressPickerScreen> {
  LatLng _pinPosition = const LatLng(11.556374, 104.928209);
  GoogleMapController? _mapCtrl;
  final _addressCtrl = TextEditingController();
  final _landmarkCtrl = TextEditingController();
  String _label = 'Home';
  bool _saving = false;

  static const _phnomPenhPresets = [
    ('BKK1 (St. 51)', 11.5522, 104.9258),
    ('Independence Monument', 11.5564, 104.9282),
    ('Riverside / Sisowath Quay', 11.5686, 104.9312),
    ('Toul Kork (TK Avenue)', 11.5806, 104.8992),
    ('AEON Mall 1', 11.5477, 104.9333),
  ];

  bool get _canShowGoogleMap =>
      !kIsWeb || (BrandConfig.googleMapsApiKey.isNotEmpty && !BrandConfig.googleMapsApiKey.startsWith('REPLACE'));

  @override
  void initState() {
    super.initState();
    final store = ref.read(storeInitProvider).valueOrNull?.store;
    final current = ref.read(cartProvider).deliveryAddress;
    if (current != null) {
      _pinPosition = LatLng(current.lat, current.lng);
      _addressCtrl.text = current.addressText;
      _landmarkCtrl.text = current.landmarkNote ?? '';
      _label = current.label;
    } else if (store?.storeLat != null && store?.storeLng != null) {
      _pinPosition = LatLng(store!.storeLat!, store.storeLng!);
      _addressCtrl.text = 'Near ${store.name}';
    } else {
      _addressCtrl.text = 'BKK1, Phnom Penh';
    }
    if (!kIsWeb) {
      _reverseGeocode(_pinPosition);
    }
  }

  @override
  void dispose() {
    _addressCtrl.dispose();
    _landmarkCtrl.dispose();
    _mapCtrl?.dispose();
    super.dispose();
  }

  Future<void> _reverseGeocode(LatLng pos) async {
    if (kIsWeb) return;
    try {
      final places = await placemarkFromCoordinates(pos.latitude, pos.longitude);
      if (places.isNotEmpty && mounted) {
        final p = places.first;
        final parts = [p.street, p.subLocality, p.locality, p.administrativeArea]
            .where((s) => s != null && s.trim().isNotEmpty)
            .toList();
        if (parts.isNotEmpty) {
          _addressCtrl.text = parts.join(', ');
        }
      }
    } catch (_) {
      if (_addressCtrl.text.isEmpty) {
        _addressCtrl.text = '${pos.latitude.toStringAsFixed(5)}, ${pos.longitude.toStringAsFixed(5)}';
      }
    }
  }

  Future<void> _useCurrentLocation() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return;
      final pos = await Geolocator.getCurrentPosition();
      final next = LatLng(pos.latitude, pos.longitude);
      setState(() => _pinPosition = next);
      await _mapCtrl?.animateCamera(CameraUpdate.newLatLngZoom(next, 16));
      await _reverseGeocode(next);
    } catch (_) {}
  }

  Future<void> _confirmAddress() async {
    final text = _addressCtrl.text.trim();
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter or select your delivery address')),
      );
      return;
    }

    final addr = CustomerAddress(
      label: _label,
      addressText: text,
      landmarkNote: _landmarkCtrl.text.trim().isEmpty ? null : _landmarkCtrl.text.trim(),
      lat: _pinPosition.latitude,
      lng: _pinPosition.longitude,
      isDefault: true,
    );

    setState(() => _saving = true);
    try {
      CustomerAddress finalAddr = addr;
      if (ref.read(authProvider).isLoggedIn) {
        finalAddr = await ref.read(apiClientProvider).createAddress(addr);
        ref.invalidate(customerAddressesProvider);
      }
      ref.read(cartProvider.notifier).setDeliveryAddress(finalAddr);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final savedAsync = ref.watch(customerAddressesProvider);
    final primary = Theme.of(context).colorScheme.primary;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Delivery Location', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(
            tooltip: 'My GPS Location',
            icon: const Icon(Icons.my_location_rounded),
            onPressed: _useCurrentLocation,
          ),
        ],
      ),
      body: Column(
        children: [
          if (_canShowGoogleMap)
            Expanded(
              flex: 5,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  GoogleMap(
                    initialCameraPosition: CameraPosition(target: _pinPosition, zoom: 15),
                    myLocationEnabled: !kIsWeb,
                    myLocationButtonEnabled: false,
                    onMapCreated: (ctrl) => _mapCtrl = ctrl,
                    onCameraMove: (pos) => _pinPosition = pos.target,
                    onCameraIdle: () => _reverseGeocode(_pinPosition),
                  ),
                  IgnorePointer(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 36),
                      child: Icon(Icons.location_pin, size: 46, color: primary),
                    ),
                  ),
                ],
              ),
            )
          else
            Container(
              width: double.infinity,
              color: primary.withOpacity(0.08),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.map_rounded, color: primary),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Quick Delivery Pin (Web Preview — Full Google Map active on Android/iOS)',
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _phnomPenhPresets.map((p) {
                      final selected = (_pinPosition.latitude - p.$2).abs() < 0.0005 &&
                          (_pinPosition.longitude - p.$3).abs() < 0.0005;
                      return ChoiceChip(
                        label: Text(p.$1),
                        selected: selected,
                        onSelected: (_) {
                          setState(() {
                            _pinPosition = LatLng(p.$2, p.$3);
                            _addressCtrl.text = '${p.$1}, Phnom Penh';
                          });
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Pinned GPS: ${_pinPosition.latitude.toStringAsFixed(5)}, ${_pinPosition.longitude.toStringAsFixed(5)}',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                  ),
                ],
              ),
            ),

          // Address form + saved addresses
          Expanded(
            flex: 6,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  savedAsync.maybeWhen(
                    data: (list) => list.isEmpty
                        ? const SizedBox.shrink()
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Saved Addresses',
                                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                              const SizedBox(height: 6),
                              SizedBox(
                                height: 42,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: list.length,
                                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                                  itemBuilder: (_, idx) {
                                    final a = list[idx];
                                    return ActionChip(
                                      avatar: const Icon(Icons.bookmark_outline, size: 16),
                                      label: Text('${a.label}: ${a.addressText}', maxLines: 1),
                                      onPressed: () {
                                        ref.read(cartProvider.notifier).setDeliveryAddress(a);
                                        Navigator.pop(context);
                                      },
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],
                          ),
                    orElse: () => const SizedBox.shrink(),
                  ),

                  Row(
                    children: ['Home', 'Work', 'Other'].map((tag) {
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(tag),
                          selected: _label == tag,
                          onSelected: (_) => setState(() => _label = tag),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _addressCtrl,
                    decoration: InputDecoration(
                      labelText: 'Street / Building Address',
                      filled: true,
                      fillColor: Colors.grey.shade100,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _landmarkCtrl,
                    decoration: InputDecoration(
                      labelText: 'Floor, Gate, or Rider Note (optional)',
                      filled: true,
                      fillColor: Colors.grey.shade100,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: FilledButton(
                      onPressed: _saving ? null : _confirmAddress,
                      style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                      child: _saving
                          ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Text('Confirm Delivery Location',
                              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
