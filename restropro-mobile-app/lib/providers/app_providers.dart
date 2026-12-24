import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/cart_models.dart';
import '../models/order_models.dart';
import '../models/store_models.dart';
import '../services/api_client.dart';
import '../services/push_service.dart';
import '../services/socket_service.dart';
import '../widgets/common.dart' show rielPerDollar;

/// Loaded in main() before the app starts.
final prefsProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError());

final apiClientProvider = Provider<MobileApiClient>((ref) => MobileApiClient());

final socketServiceProvider = Provider<CustomerSocketService>((ref) {
  final svc = CustomerSocketService();
  ref.onDispose(svc.dispose);
  return svc;
});

// Branch --------------------------------------------------------------------

/// Store code of the branch the customer orders from; null until chosen.
class BranchNotifier extends Notifier<String?> {
  static const _key = 'branch_code';

  @override
  String? build() {
    final saved = ref.watch(prefsProvider).getString(_key);
    if (saved != null) ref.read(apiClientProvider).storeCode = saved;
    return saved;
  }

  void select(String code) {
    if (code == state) return;
    ref.read(apiClientProvider).storeCode = code;
    ref.read(prefsProvider).setString(_key, code);
    state = code;
  }
}

final branchProvider = NotifierProvider<BranchNotifier, String?>(BranchNotifier.new);

/// Menu as photo tiles or as a list, remembered on the phone.
class MenuGridNotifier extends Notifier<bool> {
  static const _key = 'menu_grid';

  @override
  bool build() => ref.watch(prefsProvider).getBool(_key) ?? true;

  void set(bool grid) {
    ref.read(prefsProvider).setBool(_key, grid);
    state = grid;
  }
}

final menuGridProvider = NotifierProvider<MenuGridNotifier, bool>(MenuGridNotifier.new);

final branchesProvider = FutureProvider<List<Branch>>((ref) => ref.watch(apiClientProvider).fetchBranches());

/// Where the customer is, once they allow it. Used to sort branches.
class LocationNotifier extends Notifier<LatLng?> {
  @override
  LatLng? build() => null;

  /// Returns false when location is off or not allowed.
  Future<bool> locate() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) return false;
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(timeLimit: Duration(seconds: 15)),
      );
      state = LatLng(p.latitude, p.longitude);
      return true;
    } catch (_) {
      return false;
    }
  }
}

final locationProvider = NotifierProvider<LocationNotifier, LatLng?>(LocationNotifier.new);

/// Store details and menu of the chosen branch.
final storeInitProvider = FutureProvider<StoreInitResponse>((ref) async {
  ref.watch(branchProvider);
  final data = await ref.watch(apiClientProvider).fetchStoreInit();
  rielPerDollar = data.store.exchangeRateUsdToKhr;
  return data;
});

// Sign-in -------------------------------------------------------------------

class AuthState {
  final String? token;
  final CustomerProfile? customer;
  const AuthState({this.token, this.customer});

  bool get isLoggedIn => token != null && customer != null;
}

class AuthNotifier extends Notifier<AuthState> {
  static const _kToken = 'bongpos_customer_jwt';
  static const _kProfile = 'bongpos_customer_profile';
  static const _storage = FlutterSecureStorage();

  MobileApiClient get _api => ref.read(apiClientProvider);

  @override
  AuthState build() {
    _api.onSessionExpired = signOut;
    _restore();
    return const AuthState();
  }

  Future<void> _restore() async {
    try {
      final token = await _storage.read(key: _kToken);
      final profile = await _storage.read(key: _kProfile);
      if (token == null || profile == null || state.isLoggedIn) return;
      _start(token, CustomerProfile.fromJson(jsonDecode(profile) as Map<String, dynamic>));
    } catch (_) {
      // Unreadable storage (e.g. restored backup): the customer signs in again.
    }
  }

  void _start(String token, CustomerProfile customer) {
    _api.setSession(token);
    state = AuthState(token: token, customer: customer);
    PushNotificationService.register(_api);
  }

  Future<void> _save(({String token, CustomerProfile customer}) s) async {
    _start(s.token, s.customer);
    await _storage.write(key: _kToken, value: s.token);
    await _storage.write(
      key: _kProfile,
      value: jsonEncode({'phone': s.customer.phone, 'name': s.customer.name, 'email': s.customer.email}),
    );
  }

  Future<void> verifyOtp(String phone, String code) async => _save(await _api.verifyOtp(phone: phone, code: code));

  Future<void> updateName(String name) async => _save(await _api.updateName(name));

  Future<void> signOut() async {
    _api.setSession(null);
    ref.read(socketServiceProvider).disconnect();
    state = const AuthState();
    await _storage.delete(key: _kToken);
    await _storage.delete(key: _kProfile);
  }

  /// Removes saved addresses and devices at every branch, then signs out.
  Future<void> deleteAccount() async {
    for (final b in await _api.fetchBranches()) {
      await _api.deleteAccount(b.storeCode);
    }
    await signOut();
  }
}

final authProvider = NotifierProvider<AuthNotifier, AuthState>(AuthNotifier.new);

// Cart ----------------------------------------------------------------------

class CartState {
  final List<CartItem> items;
  final String fulfillmentType; // pickup | delivery
  final CustomerAddress? deliveryAddress;

  const CartState({this.items = const [], this.fulfillmentType = 'pickup', this.deliveryAddress});

  bool get isDelivery => fulfillmentType == 'delivery';
  int get totalCount => items.fold(0, (sum, i) => sum + i.quantity);
  double get subtotal => items.fold(0, (sum, i) => sum + i.lineTotal);
  bool get isEmpty => items.isEmpty;

  int countOf(int itemId) => items.where((i) => i.item.id == itemId).fold(0, (sum, i) => sum + i.quantity);
}

/// The cart belongs to one branch: menus and item ids differ between branches.
/// It is saved on the phone and rebuilt against the current menu.
class CartNotifier extends Notifier<CartState> {
  static const _kCart = 'cart';
  static const _kAddress = 'delivery_address';

  @override
  CartState build() {
    ref.listen(storeInitProvider, (_, next) {
      if (next.hasValue && !next.isLoading) _rebuild(next.requireValue);
    });
    final saved = ref.read(prefsProvider).getString(_kAddress);
    return CartState(
      deliveryAddress: saved == null ? null : CustomerAddress.fromJson(jsonDecode(saved) as Map<String, dynamic>),
    );
  }

  void _rebuild(StoreInitResponse data) {
    final raw = ref.read(prefsProvider).getString(_kCart);
    final saved = raw == null ? const <String, dynamic>{} : jsonDecode(raw) as Map<String, dynamic>;
    final sameBranch = saved['store'] == ref.read(branchProvider);
    final lines = [
      if (sameBranch)
        for (final l in (saved['items'] as List).cast<Map<String, dynamic>>())
          CartItem.fromMenu(
            data.menuItems,
            itemId: l['item_id'] as int,
            variantId: l['variant_id'] as int?,
            addonIds: (l['addon_ids'] as List).cast<int>(),
            comboOptionIds: ((l['combo_option_ids'] as List?) ?? const []).cast<int>(),
            quantity: l['quantity'] as int,
            notes: l['notes'] as String?,
          ),
    ].nonNulls.toList();

    final o = data.ordering;
    var type = sameBranch && saved['type'] == 'delivery' ? 'delivery' : state.fulfillmentType;
    if (type == 'delivery' && !o.deliveryEnabled) type = 'pickup';
    if (type == 'pickup' && !o.pickupEnabled && o.deliveryEnabled) type = 'delivery';
    _set(CartState(items: lines, fulfillmentType: type, deliveryAddress: state.deliveryAddress));
  }

  void _set(CartState next) {
    state = next;
    ref.read(prefsProvider).setString(
          _kCart,
          jsonEncode({
            'store': ref.read(branchProvider),
            'type': next.fulfillmentType,
            'items': next.items.map((i) => i.toApiJson()).toList(),
          }),
        );
  }

  void _setItems(List<CartItem> items) => _set(CartState(
        items: items,
        fulfillmentType: state.fulfillmentType,
        deliveryAddress: state.deliveryAddress,
      ));

  void setFulfillmentType(String type) =>
      _set(CartState(items: state.items, fulfillmentType: type, deliveryAddress: state.deliveryAddress));

  void setDeliveryAddress(CustomerAddress? address) {
    _set(CartState(items: state.items, fulfillmentType: state.fulfillmentType, deliveryAddress: address));
    final prefs = ref.read(prefsProvider);
    if (address == null) {
      prefs.remove(_kAddress);
    } else {
      prefs.setString(_kAddress, jsonEncode({'id': address.id, ...address.toJson()}));
    }
  }

  void add(CartItem line) {
    final i = state.items.indexWhere((c) => c.lineKey == line.lineKey);
    if (i < 0) return _setItems([...state.items, line]);
    final items = [...state.items];
    items[i] = items[i].withQuantity(items[i].quantity + line.quantity);
    _setItems(items);
  }

  void changeQuantity(String lineKey, int delta) => _setItems([
        for (final c in state.items)
          if (c.lineKey != lineKey) c else if (c.quantity + delta > 0) c.withQuantity(c.quantity + delta),
      ]);

  void clear() => _setItems(const []);

  /// Put a past order in the cart. Returns how many of its lines are no longer
  /// on the menu.
  int reorder(OnlineOrder order, StoreInitResponse data) {
    final lines = [
      for (final i in order.items)
        CartItem.fromMenu(
          data.menuItems,
          itemId: i.itemId,
          variantId: i.variantId,
          addonIds: i.addonIds,
          comboOptionIds: i.comboOptionIds,
          quantity: i.quantity,
          notes: i.notes,
        ),
    ];
    final available = lines.nonNulls.toList();
    if (available.isNotEmpty) _setItems(available);
    return lines.length - available.length;
  }
}

final cartProvider = NotifierProvider<CartNotifier, CartState>(CartNotifier.new);

// Favourites ----------------------------------------------------------------

/// Favourite dishes at the chosen branch, kept on the phone.
class FavouritesNotifier extends Notifier<Set<int>> {
  String get _key => 'favourites_${ref.read(branchProvider)}';

  @override
  Set<int> build() {
    ref.watch(branchProvider);
    return (ref.watch(prefsProvider).getStringList(_key) ?? const []).map(int.parse).toSet();
  }

  void toggle(int itemId) {
    state = state.contains(itemId) ? ({...state}..remove(itemId)) : {...state, itemId};
    ref.read(prefsProvider).setStringList(_key, state.map((i) => '$i').toList());
  }
}

final favouritesProvider = NotifierProvider<FavouritesNotifier, Set<int>>(FavouritesNotifier.new);

// Customer data -------------------------------------------------------------

final customerAddressesProvider = FutureProvider<List<CustomerAddress>>((ref) async {
  ref.watch(branchProvider);
  if (!ref.watch(authProvider).isLoggedIn) return const [];
  return ref.watch(apiClientProvider).fetchAddresses();
});

/// Orders at every branch. Refreshes by itself when a restaurant changes one.
final customerOrdersProvider = FutureProvider<List<OnlineOrder>>((ref) async {
  if (!ref.watch(authProvider).isLoggedIn) return const [];
  final api = ref.watch(apiClientProvider);
  final socket = ref.watch(socketServiceProvider);
  final updates = socket.statusUpdates.listen((_) => ref.invalidateSelf());
  ref.onDispose(updates.cancel);

  final orders = await api.fetchOrders();
  for (final store in {for (final o in orders) if (o.isActive) o.storeCode!}) {
    final token = await api.tokenFor(store);
    if (token != null) socket.follow(token);
  }
  return orders;
});

/// Loyalty points for the signed-in customer; null when signed out. Refreshes
/// when an order changes, because finishing one earns points.
final customerLoyaltyProvider = FutureProvider<LoyaltyInfo?>((ref) async {
  ref.watch(branchProvider);
  if (!ref.watch(authProvider).isLoggedIn) return null;
  final updates = ref.watch(socketServiceProvider).statusUpdates.listen((_) => ref.invalidateSelf());
  ref.onDispose(updates.cancel);
  return ref.watch(apiClientProvider).fetchLoyalty();
});
