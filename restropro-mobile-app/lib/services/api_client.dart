import 'package:dio/dio.dart';
import '../config/brand_config.dart';
import '../l10n/l10n.dart';
import '../models/cart_models.dart';
import '../models/order_models.dart';
import '../models/store_models.dart';

/// Server messages are fixed texts, except those that quote a dish name.
String _translate(String message) {
  final dish = RegExp(r'^"(.+)" is sold out').firstMatch(message)?[1];
  final combo = RegExp(r'^Please choose the items for "(.+)" again').firstMatch(message)?[1];
  if (combo != null) return tr('Please choose the items for "{name}" again.', {'name': combo});
  return dish == null ? tr(message) : tr('"{name}" is sold out or has insufficient stock.', {'name': dish});
}

/// A message that can be shown to the customer as is.
class ApiException implements Exception {
  final String message;
  final int? statusCode;
  ApiException(this.message, [this.statusCode]);

  @override
  String toString() => message;
}

/// Customer API of one business. Every call goes to one branch (store code).
///
/// The customer signs in once. The server binds each session to one branch, so
/// the first call to another branch swaps the session for one of that branch.
class MobileApiClient {
  MobileApiClient() : _dio = Dio() {
    _dio.options = BaseOptions(
      baseUrl: '$_base/api/v1/mobile/',
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 20),
      contentType: 'application/json',
    );
  }

  static final _base = BrandConfig.apiBaseUrl.replaceAll(RegExp(r'/$'), '');
  final Dio _dio;

  /// Branch used when a call does not name one.
  String storeCode = BrandConfig.storeCode;

  String? _session;
  final Map<String, String> _branchTokens = {};

  /// Called when the server no longer accepts the customer's session.
  void Function()? onSessionExpired;

  /// Session from sign-in; null when signed out.
  void setSession(String? token) {
    _session = token;
    _branchTokens.clear();
  }

  /// Session for one branch, or null when signed out.
  Future<String?> tokenFor(String store) async {
    final session = _session;
    if (session == null) return null;
    final known = _branchTokens[store];
    if (known != null) return known;
    final res = await _send('POST', store, '/auth/branch-token', token: session);
    // Signed out, or signed in as someone else, while waiting.
    if (session != _session) return null;
    return _branchTokens[store] = res['token'].toString();
  }

  Future<Map<String, dynamic>> _send(
    String method,
    String store,
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    String? token,
  }) async {
    try {
      final res = await _dio.request<Map<String, dynamic>>(
        '${Uri.encodeComponent(store)}$path',
        data: data,
        queryParameters: query,
        options: Options(
          method: method,
          headers: {if (token != null) 'Authorization': 'Bearer $token'},
        ),
      );
      return res.data ?? const {};
    } on DioException catch (e) {
      final body = e.response?.data;
      final code = body is Map ? body['code'] : null;
      if (token != null &&
          (code == 'INVALID_CUSTOMER_TOKEN' || code == 'TENANT_MISMATCH' || code == 'CUSTOMER_AUTH_REQUIRED')) {
        onSessionExpired?.call();
      }
      if (body is Map && body['message'] != null) {
        throw ApiException(_translate(body['message'].toString()), e.response?.statusCode);
      }
      throw ApiException(tr('No connection. Check your internet and try again.'), e.response?.statusCode);
    }
  }

  /// Call as the signed-in customer.
  Future<Map<String, dynamic>> _auth(String method, String path,
      {String? store, Object? data, Map<String, dynamic>? query}) async {
    final target = store ?? storeCode;
    final token = await tokenFor(target);
    if (token == null) throw ApiException(tr('Please sign in to continue.'), 401);
    return _send(method, target, path, data: data, query: query, token: token);
  }

  List<T> _list<T>(Object? raw, T Function(Map<String, dynamic>) parse) =>
      ((raw as List?) ?? const []).map((e) => parse(e as Map<String, dynamic>)).toList();

  // Store -------------------------------------------------------------------

  Future<StoreInitResponse> fetchStoreInit() async =>
      StoreInitResponse.fromJson(await _send('GET', storeCode, '/init'), _base);

  /// Every branch of the business this app was built for.
  Future<List<Branch>> fetchBranches() async =>
      _list((await _send('GET', BrandConfig.storeCode, '/branches'))['branches'], Branch.fromJson);

  Future<OrderQuote> fetchQuote({
    required List<CartItem> items,
    required String fulfillmentType,
    CustomerAddress? deliveryAddress,
    String? promoCode,
    bool usePoints = false,
  }) async {
    // Signed in, the server also counts points and member discounts.
    final res = await _send('POST', storeCode, '/quote', token: await tokenFor(storeCode), data: {
      'items': items.map((i) => i.toApiJson()).toList(),
      'fulfillment_type': fulfillmentType,
      if (fulfillmentType == 'delivery') 'delivery_address': deliveryAddress?.toJson(),
      if (promoCode != null) 'promo_code': promoCode,
      'redeem_points': usePoints,
    });
    return OrderQuote.fromJson(res['quote'] as Map<String, dynamic>);
  }

  // Sign-in -----------------------------------------------------------------

  Future<OtpRequest> requestOtp(String phone) async =>
      OtpRequest.fromJson(await _send('POST', storeCode, '/auth/request-otp', data: {'phone': phone}));

  Future<({String token, CustomerProfile customer})> verifyOtp({
    required String phone,
    required String code,
  }) async {
    final res = await _send('POST', storeCode, '/auth/verify-otp', data: {'phone': phone, 'code': code});
    return _signedIn(res);
  }

  ({String token, CustomerProfile customer}) _signedIn(Map<String, dynamic> res) => (
        token: res['token'].toString(),
        customer: CustomerProfile.fromJson(res['customer'] as Map<String, dynamic>),
      );

  Future<({String token, CustomerProfile customer})> updateName(String name) async =>
      _signedIn(await _auth('PATCH', '/profile', data: {'name': name}));

  Future<void> deleteAccount(String store) => _auth('DELETE', '/account', store: store);

  Future<void> registerFcmToken(String fcmToken, String platform) =>
      _auth('POST', '/auth/fcm-token', data: {'fcm_token': fcmToken, 'platform': platform});

  Future<LoyaltyInfo> fetchLoyalty() async =>
      LoyaltyInfo.fromJson((await _auth('GET', '/loyalty'))['loyalty'] as Map<String, dynamic>);

  // Addresses ---------------------------------------------------------------

  Future<List<CustomerAddress>> fetchAddresses() async =>
      _list((await _auth('GET', '/addresses'))['addresses'], CustomerAddress.fromJson);

  Future<CustomerAddress> createAddress(CustomerAddress address) async => CustomerAddress.fromJson(
      (await _auth('POST', '/addresses', data: address.toJson()))['address'] as Map<String, dynamic>);

  Future<void> deleteAddress(int id) => _auth('DELETE', '/addresses/$id');

  // Orders ------------------------------------------------------------------

  Future<({OnlineOrder order, PaymentSession? payment})> createOrder({
    required List<CartItem> items,
    required String fulfillmentType,
    String? scheduledForIso,
    CustomerAddress? deliveryAddress,
    String? notes,
    required String paymentMethod,
    String? promoCode,
    bool usePoints = false,
    required double expectedTotal,
  }) async {
    final res = await _auth('POST', '/orders', data: {
      'items': items.map((i) => i.toApiJson()).toList(),
      'fulfillment_type': fulfillmentType,
      'schedule_type': scheduledForIso == null ? 'asap' : 'scheduled',
      'scheduled_for': scheduledForIso,
      if (fulfillmentType == 'delivery') 'delivery_address': deliveryAddress?.toJson(),
      if (notes != null && notes.isNotEmpty) 'notes': notes,
      'payment_method': paymentMethod,
      if (promoCode != null) 'promo_code': promoCode,
      'redeem_points': usePoints,
      // Refused when the price changed since the customer saw it.
      'expected_total': expectedTotal,
    });
    final payment = res['paymentSession'];
    return (
      order: OnlineOrder.fromJson(res['order'] as Map<String, dynamic>),
      payment: payment is Map<String, dynamic> ? PaymentSession.fromJson(payment) : null,
    );
  }

  /// Orders at every branch, newest first.
  Future<List<OnlineOrder>> fetchOrders() async =>
      _list((await _auth('GET', '/orders', query: {'all_branches': '1'}))['orders'], OnlineOrder.fromJson);

  Future<OnlineOrder> fetchOrder(String store, int id) => _order('GET', store, '/orders/$id');
  Future<OnlineOrder> cancelOrder(String store, int id) => _order('POST', store, '/orders/$id/cancel');
  Future<void> rateOrder(String store, int id, int stars, String comment) => _auth('POST', '/orders/$id/rating',
      store: store, data: {'rating': stars, if (comment.isNotEmpty) 'comment': comment});
  Future<OnlineOrder> simulateSandboxPayment(String store, int id) =>
      _order('POST', store, '/orders/$id/simulate-payment');

  Future<OnlineOrder> _order(String method, String store, String path) async =>
      OnlineOrder.fromJson((await _auth(method, path, store: store))['order'] as Map<String, dynamic>);
}
