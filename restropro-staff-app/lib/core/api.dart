import 'package:dio/dio.dart';

class ApiException implements Exception {
  ApiException(this.message, {this.statusCode, this.code});
  final String message;
  final int? statusCode;
  final String? code;

  /// No reply from the server at all (Wi-Fi down, server unreachable).
  bool get isNetwork => statusCode == null;

  /// The server is restarting or too busy: the same request can work later.
  bool get isTemporary =>
      isNetwork || const {408, 429, 502, 503, 504}.contains(statusCode);

  /// No clear answer, so the request may or may not have been carried out.
  bool get isUncertain => isNetwork || statusCode == 408 || statusCode! >= 500;

  bool get needsManagerPin =>
      code == 'MANAGER_PIN_REQUIRED' || code == 'INVALID_MANAGER_PIN';
  @override
  String toString() => message;
}

/// Thin wrapper over Dio that talks to the POS AllKh backend (`/api/v1`).
///
/// Uses a Bearer access token and refreshes it once on a 401 with the
/// refresh token (`/auth/refresh-token` reads `x-refresh-token`).
class Api {
  Api({required String baseUrl}) : _dio = Dio() {
    setBaseUrl(baseUrl);
    _dio.options.connectTimeout = const Duration(seconds: 15);
    _dio.options.receiveTimeout = const Duration(seconds: 30);
    _dio.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) {
        if (accessToken != null) {
          options.headers['Authorization'] = 'Bearer $accessToken';
        }
        if (registerId != null) {
          options.headers['X-Register-Id'] = registerId.toString();
        }
        handler.next(options);
      },
      onError: (e, handler) async {
        final isAuthCall = e.requestOptions.path.contains('/auth/');
        final retried = e.requestOptions.extra['retried'] == true;
        if (e.response?.statusCode == 401 &&
            !isAuthCall &&
            !retried &&
            refreshToken != null) {
          final ok = await _refresh();
          if (ok) {
            final opts = e.requestOptions;
            opts.extra['retried'] = true;
            opts.headers['Authorization'] = 'Bearer $accessToken';
            try {
              final res = await _dio.fetch(opts);
              return handler.resolve(res);
            } catch (err) {
              if (err is DioException) return handler.next(err);
            }
          } else {
            onSessionExpired?.call();
          }
        }
        handler.next(e);
      },
    ));
  }

  final Dio _dio;
  String baseUrl = '';
  String? accessToken;
  String? refreshToken;
  int? registerId;
  void Function(String newAccessToken)? onTokenRefreshed;
  void Function()? onSessionExpired;

  void setBaseUrl(String url) {
    baseUrl = url.trim().replaceAll(RegExp(r'/+$'), '');
    _dio.options.baseUrl = '$baseUrl/api/v1';
  }

  /// Where uploaded images are served from when no cloud storage is set up.
  String get publicBase => '$baseUrl/public';

  Future<bool> _refresh() async {
    try {
      final res = await _dio.post('/auth/refresh-token',
          data: {'refreshToken': refreshToken},
          options: Options(headers: {'x-refresh-token': refreshToken}));
      final token = res.data['newAccessToken'] as String?;
      if (token == null) return false;
      accessToken = token;
      onTokenRefreshed?.call(token);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<dynamic> get(String path, {Map<String, dynamic>? query}) =>
      _wrap(() => _dio.get(path, queryParameters: query));

  Future<dynamic> post(String path, [Object? data]) =>
      _wrap(() => _dio.post(path, data: data ?? {}));

  Future<dynamic> patch(String path, [Object? data]) =>
      _wrap(() => _dio.patch(path, data: data ?? {}));

  Future<dynamic> put(String path, [Object? data]) =>
      _wrap(() => _dio.put(path, data: data ?? {}));

  Future<dynamic> _wrap(Future<Response> Function() call) async {
    try {
      final res = await call();
      return res.data;
    } on DioException catch (e) {
      final data = e.response?.data;
      String message;
      String? code;
      if (data is Map && data['message'] != null) {
        message = data['message'].toString();
        code = data['code']?.toString();
      } else if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.connectionError) {
        message =
            'Cannot reach the server at $baseUrl. Check the address and Wi-Fi.';
      } else if (e.response?.statusCode == 403) {
        message = 'Your account does not have permission for this.';
      } else {
        message = e.message ?? 'Something went wrong.';
      }
      throw ApiException(message,
          statusCode: e.response?.statusCode, code: code);
    }
  }
}
