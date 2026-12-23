import 'dart:async';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'api_client.dart';

/// Order status push messages. Does nothing until the app is built with its
/// Firebase files (google-services.json / GoogleService-Info.plist).
class PushNotificationService {
  static StreamSubscription<String>? _refresh;

  static Future<void> register(MobileApiClient api) async {
    if (kIsWeb) return;
    final platform = defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';
    try {
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission();
      final token = await messaging.getToken();
      if (token != null) await api.registerFcmToken(token, platform);
      await _refresh?.cancel();
      _refresh = messaging.onTokenRefresh.listen((t) => api.registerFcmToken(t, platform).ignore());
    } catch (_) {
      // Firebase is not set up, or the customer declined notifications.
    }
  }
}
