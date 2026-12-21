import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Keeps the app process alive with a small "Watching for guest requests"
/// foreground service, so the alert poller keeps running with the screen
/// off, and shows system notifications (sound + vibration) for new alerts
/// while the app is not on screen. Android only; a no-op elsewhere.
class BackgroundAlerts {
  BackgroundAlerts._();

  static final _notes = FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static int _nextId = 1000;

  /// Bumped when the channel's sound/vibration changes: Android freezes a
  /// channel's settings once it exists.
  static const _channelId = 'guest_alerts_v1';

  static bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Ask for notification permission, set up the channel and start the
  /// keep-alive service. Safe to call more than once.
  static Future<void> start() async {
    if (!_android) return;
    try {
      if (!_ready) {
        await _notes.initialize(
          settings: const InitializationSettings(
              android: AndroidInitializationSettings('@mipmap/ic_launcher')),
          onDidReceiveNotificationResponse: (_) =>
              FlutterForegroundTask.launchApp(),
        );
        final android = _notes.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
        await android?.requestNotificationsPermission();
        _ready = true;
      }

      FlutterForegroundTask.init(
        androidNotificationOptions: AndroidNotificationOptions(
          channelId: 'staff_watch',
          channelName: 'Watching for requests',
          channelDescription:
              'Keeps the staff app listening for guest requests while the screen is off.',
          onlyAlertOnce: true,
        ),
        iosNotificationOptions: const IOSNotificationOptions(
            showNotification: false, playSound: false),
        foregroundTaskOptions: ForegroundTaskOptions(
          eventAction: ForegroundTaskEventAction.nothing(),
          autoRunOnBoot: false,
          autoRunOnMyPackageReplaced: false,
          allowWakeLock: true,
          allowWifiLock: true,
        ),
      );
      if (await FlutterForegroundTask.isRunningService) return;
      await FlutterForegroundTask.startService(
        serviceId: 220,
        serviceTypes: [ForegroundServiceTypes.remoteMessaging],
        notificationTitle: 'Bong POS Staff',
        notificationText: 'Listening for guest requests and QR orders',
        callback: _startCallback,
      );
    } catch (e) {
      debugPrint('BackgroundAlerts.start failed: $e');
    }
  }

  /// Stop the keep-alive service (sign out or alerts turned off).
  static Future<void> stop() async {
    if (!_android) return;
    try {
      if (await FlutterForegroundTask.isRunningService) {
        await FlutterForegroundTask.stopService();
      }
    } catch (_) {}
  }

  /// A system notification with the request chime and a vibration pattern.
  static Future<void> notify(String title, String body,
      {required bool sound, required bool vibrate}) async {
    if (!_android || !_ready) return;
    // One channel per sound/vibration combination, since Android locks a
    // channel's sound and vibration after it is created.
    final id = '${_channelId}_${sound ? 's' : 'q'}${vibrate ? 'v' : 'n'}';
    try {
      await _notes.show(
        id: _nextId++,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            id,
            'Guest requests',
            channelDescription: 'New guest requests and QR orders',
            importance: Importance.max,
            priority: Priority.high,
            category: AndroidNotificationCategory.alarm,
            playSound: sound,
            sound: sound
                ? const RawResourceAndroidNotificationSound('request')
                : null,
            enableVibration: vibrate,
            vibrationPattern: vibrate
                ? Int64List.fromList([0, 300, 150, 300, 150, 500])
                : null,
            fullScreenIntent: false,
            ticker: title,
          ),
        ),
      );
    } catch (e) {
      debugPrint('BackgroundAlerts.notify failed: $e');
    }
  }
}

@pragma('vm:entry-point')
void _startCallback() {
  FlutterForegroundTask.setTaskHandler(_KeepAliveHandler());
}

/// Does nothing itself: the service only keeps the process (and the
/// poller in the main isolate) running.
class _KeepAliveHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}

  @override
  void onNotificationPressed() => FlutterForegroundTask.launchApp();
}
