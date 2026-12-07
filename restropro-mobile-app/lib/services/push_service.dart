import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'api_client.dart';

class PushNotificationService {
  static String get _platformName {
    if (kIsWeb) return 'web';
    return defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';
  }

  /// Request OS push permission & return the device FCM token (or null if Firebase isn't configured yet).
  static Future<String?> initAndGetToken() async {
    if (kIsWeb) return null;
    try {
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(alert: true, badge: true, sound: true);
      return await messaging.getToken();
    } catch (_) {
      return null;
    }
  }

  static Future<void> syncTokenToBackend(MobileApiClient api) async {
    if (kIsWeb) return;
    try {
      final token = await initAndGetToken();
      if (token != null && token.isNotEmpty) {
        await api.registerFcmToken(token, _platformName);
      }
      FirebaseMessaging.instance.onTokenRefresh.listen((newToken) {
        api.registerFcmToken(newToken, _platformName);
      });
    } catch (_) {
      // Safe no-op when running locally without google-services.json / GoogleService-Info.plist
    }
  }
}
