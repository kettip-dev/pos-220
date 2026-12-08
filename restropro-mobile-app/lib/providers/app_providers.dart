import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../models/cart_models.dart';
import '../models/order_models.dart';
import '../models/store_models.dart';
import '../services/api_client.dart';
import '../services/push_service.dart';
import '../services/socket_service.dart';

final apiClientProvider = Provider<MobileApiClient>((ref) => MobileApiClient());

final socketServiceProvider = Provider<CustomerSocketService>((ref) {
  final svc = CustomerSocketService();
  ref.onDispose(svc.dispose);
  return svc;
});

// ============================================================================
// Store & Catalog Provider
// ============================================================================

final storeInitProvider = FutureProvider<StoreInitResponse>((ref) async {
  final api = ref.watch(apiClientProvider);
  return api.fetchStoreInit();
});

// ============================================================================
// Customer Auth State (Phone + OTP JWT persisted in Secure Storage)
// ============================================================================

class AuthState {
  final String? token;
  final CustomerProfile? customer;
  final bool initialized;

  const AuthState({this.token, this.customer, this.initialized = false});

  bool get isLoggedIn => token != null && token!.isNotEmpty && customer != null;
}

class AuthNotifier extends StateNotifier<AuthState> {
  static const _kToken = 'bongpos_customer_jwt';
  static const _kProfile = 'bongpos_customer_profile';
  final MobileApiClient _api;
  final CustomerSocketService _socket;
  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  AuthNotifier(this._api, this._socket) : super(const AuthState()) {
    _restore();
  }

  Future<void> _restore() async {
    try {
      final token = await _storage.read(key: _kToken);
      final rawProfile = await _storage.read(key: _kProfile);
      if (token != null && token.isNotEmpty && rawProfile != null) {
        final profile = CustomerProfile.fromJson(
          jsonDecode(rawProfile) as Map<String, dynamic>,
        );
        _api.setToken(token);
        _socket.connectAndJoin(token: token);
        PushNotificationService.syncTokenToBackend(_api);
        state = AuthState(token: token, customer: profile, initialized: true);
        return;
      }
    } catch (_) {}
    state = const AuthState(initialized: true);
  }

  Future<Map<String, dynamic>> requestOtp(String phone) => _api.requestOtp(phone);

  Future<void> verifyOtp({
    required String phone,
    required String code,
    String? name,
  }) async {
    final fcmToken = await PushNotificationService.initAndGetToken();
    final res = await _api.verifyOtp(
      phone: phone,
      code: code,
      name: name,
      fcmToken: fcmToken,
    );
    await _storage.write(key: _kToken, value: res.token);
    await _storage.write(
      key: _kProfile,
      value: jsonEncode({'phone': res.customer.phone, 'name': res.customer.name, 'email': res.customer.email}),
    );
    _socket.connectAndJoin(token: res.token);
    state = AuthState(token: res.token, customer: res.customer, initialized: true);
  }

  Future<void> logout() async {
    await _storage.delete(key: _kToken);
    await _storage.delete(key: _kProfile);
    _api.setToken(null);
    _socket.disconnect();
    state = const AuthState(initialized: true);
  }
}

final authProvider = StateNotifierProvider<AuthNotifier, AuthState>((ref) {
  return AuthNotifier(ref.watch(apiClientProvider), ref.watch(socketServiceProvider));
});

// ============================================================================
// Cart & Fulfillment State (Pickup / Delivery + Delivery Address)
// ============================================================================

class CartState {
  final List<CartItem> items;
  final String fulfillmentType; // 'pickup' | 'delivery'
  final CustomerAddress? deliveryAddress;

  const CartState({
    this.items = const [],
    this.fulfillmentType = 'pickup',
    this.deliveryAddress,
  });

  int get totalCount => items.fold(0, (sum, i) => sum + i.quantity);
  double get subtotal => items.fold(0, (sum, i) => sum + i.lineTotal);
  bool get isEmpty => items.isEmpty;

  CartState copyWith({
    List<CartItem>? items,
    String? fulfillmentType,
    CustomerAddress? deliveryAddress,
    bool clearAddress = false,
  }) =>
      CartState(
        items: items ?? this.items,
        fulfillmentType: fulfillmentType ?? this.fulfillmentType,
        deliveryAddress: clearAddress ? null : (deliveryAddress ?? this.deliveryAddress),
      );
}

class CartNotifier extends StateNotifier<CartState> {
  CartNotifier() : super(const CartState());

  void setFulfillmentType(String type) {
    state = state.copyWith(fulfillmentType: type == 'delivery' ? 'delivery' : 'pickup');
  }

  void setDeliveryAddress(CustomerAddress address) {
    state = state.copyWith(deliveryAddress: address, fulfillmentType: 'delivery');
  }

  void addItem({
    required MenuItemModel item,
    MenuVariant? variant,
    List<MenuAddon> addons = const [],
    int quantity = 1,
    String? notes,
  }) {
    final sortedAddonIds = addons.map((a) => a.id).toList()..sort();
    final key = '${item.id}_${variant?.id ?? 0}_${sortedAddonIds.join(",")}_${(notes ?? "").trim()}';

    final existingIdx = state.items.indexWhere((c) => c.lineKey == key);
    if (existingIdx >= 0) {
      final updated = [...state.items];
      updated[existingIdx] = updated[existingIdx].copyWith(
        quantity: updated[existingIdx].quantity + quantity,
      );
      state = state.copyWith(items: updated);
    } else {
      state = state.copyWith(
        items: [
          ...state.items,
          CartItem(
            lineKey: key,
            item: item,
            variant: variant,
            addons: addons,
            quantity: quantity,
            notes: notes,
          ),
        ],
      );
    }
  }

  void updateQuantity(String lineKey, int delta) {
    final updated = <CartItem>[];
    for (final ci in state.items) {
      if (ci.lineKey == lineKey) {
        final next = ci.quantity + delta;
        if (next > 0) updated.add(ci.copyWith(quantity: next));
      } else {
        updated.add(ci);
      }
    }
    state = state.copyWith(items: updated);
  }

  void clearCart() {
    state = state.copyWith(items: const []);
  }
}

final cartProvider = StateNotifierProvider<CartNotifier, CartState>((ref) => CartNotifier());

// ============================================================================
// Customer Addresses & Orders Providers
// ============================================================================

final customerAddressesProvider = FutureProvider<List<CustomerAddress>>((ref) async {
  final auth = ref.watch(authProvider);
  if (!auth.isLoggedIn) return const [];
  return ref.watch(apiClientProvider).fetchAddresses();
});

final customerOrdersProvider = FutureProvider<List<OnlineOrder>>((ref) async {
  final auth = ref.watch(authProvider);
  if (!auth.isLoggedIn) return const [];
  return ref.watch(apiClientProvider).fetchOrders();
});

/// Loyalty points for the signed-in customer; null when signed out.
final customerLoyaltyProvider = FutureProvider<LoyaltyInfo?>((ref) async {
  final auth = ref.watch(authProvider);
  if (!auth.isLoggedIn) return null;
  return ref.watch(apiClientProvider).fetchLoyalty();
});
