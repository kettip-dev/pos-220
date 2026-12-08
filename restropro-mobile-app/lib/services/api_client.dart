import 'package:dio/dio.dart';
import '../config/brand_config.dart';
import '../models/cart_models.dart';
import '../models/order_models.dart';
import '../models/store_models.dart';

class MobileApiClient {
  late final Dio _dio;
  String? _authToken;

  MobileApiClient() {
    final base = BrandConfig.apiBaseUrl.replaceAll(RegExp(r'/$'), '');
    _dio = Dio(
      BaseOptions(
        baseUrl: '$base/api/v1/mobile/${BrandConfig.storeCode}',
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 20),
        headers: {'Content-Type': 'application/json'},
      ),
    );

    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (_authToken != null && _authToken!.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $_authToken';
          }
          handler.next(options);
        },
      ),
    );
  }

  void setToken(String? token) {
    _authToken = token;
  }

  String _extractError(Object err) {
    if (err is DioException) {
      final data = err.response?.data;
      if (data is Map && data['message'] != null) {
        return data['message'].toString();
      }
      return err.message ?? 'Network error. Please check your connection.';
    }
    return err.toString();
  }

  Future<StoreInitResponse> fetchStoreInit() async {
    try {
      final res = await _dio.get('/init');
      return StoreInitResponse.fromJson(
        res.data as Map<String, dynamic>,
        BrandConfig.apiBaseUrl,
      );
    } catch (e) {
      throw Exception(_extractError(e));
    }
  }

  Future<Map<String, dynamic>> requestOtp(String phone) async {
    try {
      final res = await _dio.post('/auth/request-otp', data: {'phone': phone});
      return Map<String, dynamic>.from(res.data as Map);
    } catch (e) {
      throw Exception(_extractError(e));
    }
  }

  Future<({String token, CustomerProfile customer})> verifyOtp({
    required String phone,
    required String code,
    String? name,
    String? fcmToken,
    String platform = 'android',
  }) async {
    try {
      final res = await _dio.post(
        '/auth/verify-otp',
        data: {
          'phone': phone,
          'code': code,
          if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
          if (fcmToken != null && fcmToken.isNotEmpty) 'fcm_token': fcmToken,
          'platform': platform,
        },
      );
      final data = res.data as Map<String, dynamic>;
      final token = data['token'].toString();
      final customer = CustomerProfile.fromJson(data['customer'] as Map<String, dynamic>);
      setToken(token);
      return (token: token, customer: customer);
    } catch (e) {
      throw Exception(_extractError(e));
    }
  }

  Future<void> registerFcmToken(String fcmToken, String platform) async {
    try {
      await _dio.post('/auth/fcm-token', data: {'fcm_token': fcmToken, 'platform': platform});
    } catch (_) {
      // Non-fatal
    }
  }

  Future<List<CustomerAddress>> fetchAddresses() async {
    try {
      final res = await _dio.get('/addresses');
      final list = (res.data['addresses'] as List?) ?? [];
      return list.map((e) => CustomerAddress.fromJson(e as Map<String, dynamic>)).toList();
    } catch (e) {
      throw Exception(_extractError(e));
    }
  }

  Future<CustomerAddress> createAddress(CustomerAddress address) async {
    try {
      final res = await _dio.post('/addresses', data: address.toJson());
      return CustomerAddress.fromJson(res.data['address'] as Map<String, dynamic>);
    } catch (e) {
      throw Exception(_extractError(e));
    }
  }

  Future<void> deleteAddress(int addressId) async {
    try {
      await _dio.delete('/addresses/$addressId');
    } catch (e) {
      throw Exception(_extractError(e));
    }
  }

  Future<OrderQuote> fetchQuote({
    required List<CartItem> items,
    required String fulfillmentType,
    CustomerAddress? deliveryAddress,
  }) async {
    try {
      final res = await _dio.post(
        '/quote',
        data: {
          'items': items.map((i) => i.toApiJson()).toList(),
          'fulfillment_type': fulfillmentType,
          if (fulfillmentType == 'delivery' && deliveryAddress != null)
            'delivery_address': deliveryAddress.toJson(),
        },
      );
      return OrderQuote.fromJson(res.data['quote'] as Map<String, dynamic>);
    } catch (e) {
      throw Exception(_extractError(e));
    }
  }

  Future<({OnlineOrder order, PaymentSession? paymentSession})> createOrder({
    required List<CartItem> items,
    required String fulfillmentType,
    required String scheduleType,
    String? scheduledForIso,
    CustomerAddress? deliveryAddress,
    String? notes,
    required String paymentMethod,
  }) async {
    try {
      final res = await _dio.post(
        '/orders',
        data: {
          'items': items.map((i) => i.toApiJson()).toList(),
          'fulfillment_type': fulfillmentType,
          'schedule_type': scheduleType,
          if (scheduleType == 'scheduled' && scheduledForIso != null)
            'scheduled_for': scheduledForIso,
          if (fulfillmentType == 'delivery' && deliveryAddress != null)
            'delivery_address': deliveryAddress.toJson(),
          if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
          'payment_method': paymentMethod,
        },
      );
      final data = res.data as Map<String, dynamic>;
      return (
        order: OnlineOrder.fromJson(data['order'] as Map<String, dynamic>),
        paymentSession: data['paymentSession'] is Map<String, dynamic>
            ? PaymentSession.fromJson(data['paymentSession'] as Map<String, dynamic>)
            : null,
      );
    } catch (e) {
      throw Exception(_extractError(e));
    }
  }

  Future<List<OnlineOrder>> fetchOrders() async {
    try {
      final res = await _dio.get('/orders');
      final list = (res.data['orders'] as List?) ?? [];
      return list.map((e) => OnlineOrder.fromJson(e as Map<String, dynamic>)).toList();
    } catch (e) {
      throw Exception(_extractError(e));
    }
  }

  Future<LoyaltyInfo> fetchLoyalty() async {
    try {
      final res = await _dio.get('/loyalty');
      return LoyaltyInfo.fromJson((res.data['loyalty'] as Map).cast<String, dynamic>());
    } catch (e) {
      throw Exception(_extractError(e));
    }
  }

  Future<OnlineOrder> fetchOrderDetail(int orderId) async {
    try {
      final res = await _dio.get('/orders/$orderId');
      return OnlineOrder.fromJson(res.data['order'] as Map<String, dynamic>);
    } catch (e) {
      throw Exception(_extractError(e));
    }
  }

  Future<OnlineOrder> simulateSandboxPayment(int orderId) async {
    try {
      final res = await _dio.post('/orders/$orderId/simulate-payment');
      return OnlineOrder.fromJson(res.data['order'] as Map<String, dynamic>);
    } catch (e) {
      throw Exception(_extractError(e));
    }
  }
}
