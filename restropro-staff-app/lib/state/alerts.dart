import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vibration/vibration.dart';

import '../core/staff_api.dart';
import 'background_alerts.dart';

/// Something new that staff should notice: a guest request or a QR order.
class StaffAlert {
  StaffAlert(this.kind, this.title, this.subtitle);
  final String kind; // 'request' | 'qr'
  final String title;
  final String subtitle;
}

/// Polls guest requests (and QR orders for cashiers) while the app is open
/// and plays a chime + vibration when a new one arrives. Items already seen
/// at start-up never alert.
class AlertWatcher {
  AlertWatcher({
    required this.api,
    required this.watchRequests,
    required this.watchQr,
    required this.onAlert,
    required this.onCounts,
    required this.isForeground,
  });

  final StaffApi api;
  final bool watchRequests;
  final bool watchQr;
  final void Function(StaffAlert alert) onAlert;
  final void Function(int openRequests, int pendingQr) onCounts;

  /// False while the app is in the background or the screen is off; then
  /// alerts go out as system notifications instead of the in-app banner.
  final bool Function() isForeground;

  static bool sound = true;
  static bool vibrate = true;
  static bool repeat = true;

  static Future<void> loadPrefs() async {
    final p = await SharedPreferences.getInstance();
    sound = p.getBool('alert_sound') ?? true;
    vibrate = p.getBool('alert_vibrate') ?? true;
    repeat = p.getBool('alert_repeat') ?? true;
  }

  static Future<void> setPref(String key, bool v) async {
    switch (key) {
      case 'sound':
        sound = v;
      case 'vibrate':
        vibrate = v;
      case 'repeat':
        repeat = v;
    }
    final p = await SharedPreferences.getInstance();
    await p.setBool('alert_$key', v);
  }

  final _player = AudioPlayer();
  Timer? _timer;
  Set<int>? _seenRequests;
  Set<int>? _seenQr;
  int _ticks = 0;
  int _open = 0;
  int _qr = 0;
  final Set<int> _alerted = {};
  bool _waiting = false;

  void start() {
    _player.setReleaseMode(ReleaseMode.stop);
    // Play through the media stream, mixing with other audio.
    _player.setAudioContext(AudioContext(
      android: const AudioContextAndroid(
        usageType: AndroidUsageType.notification,
        contentType: AndroidContentType.sonification,
        audioFocus: AndroidAudioFocus.gainTransientMayDuck,
      ),
    ));
    _poll();
    _timer = Timer.periodic(const Duration(seconds: 8), (_) => _poll());
  }

  void dispose() {
    _timer?.cancel();
    _player.dispose();
  }

  /// Chime and buzz once, honouring the user's switches.
  Future<void> ring() async {
    if (sound) {
      try {
        await _player.stop();
        await _player.play(AssetSource('sounds/request.wav'), volume: 1);
      } catch (_) {
        SystemSound.play(SystemSoundType.alert);
      }
    }
    if (vibrate) {
      try {
        if (await Vibration.hasVibrator()) {
          await Vibration.vibrate(pattern: [0, 300, 150, 300, 150, 500]);
        } else {
          await HapticFeedback.heavyImpact();
        }
      } catch (_) {}
    }
  }

  Future<void> _poll() async {
    _ticks++;
    final fresh = <StaffAlert>[];
    if (watchRequests) {
      try {
        final list = await api.requests();
        final open = list.where((r) => r.status == 'open').toList();
        _open = open.length;
        final ids = open.map((r) => r.id).toSet();
        if (_seenRequests != null) {
          for (final r in open.where((r) => !_seenRequests!.contains(r.id))) {
            _alerted.add(r.id);
            fresh.add(
                StaffAlert('request', r.tableTitle ?? 'Table', r.reasonLabel));
          }
        }
        _seenRequests = {...?_seenRequests, ...ids};
        _alerted.retainAll(ids);
        _waiting = _alerted.isNotEmpty;
      } catch (_) {}
    }
    if (watchQr) {
      try {
        final list = await api.qrOrders();
        _qr = list.length;
        final ids = list.map((o) => o.id).toSet();
        if (_seenQr != null) {
          for (final o in list.where((o) => !_seenQr!.contains(o.id))) {
            fresh.add(StaffAlert('qr', o.tableTitle ?? 'QR order #${o.id}',
                'New QR order · ${o.items.length} items'));
          }
        }
        _seenQr = {...?_seenQr, ...ids};
      } catch (_) {}
    }
    onCounts(_open, _qr);
    final front = isForeground();
    if (fresh.isNotEmpty) {
      if (front) {
        for (final a in fresh) {
          onAlert(a);
        }
        await ring();
      } else {
        for (final a in fresh) {
          await BackgroundAlerts.notify(a.title, a.subtitle,
              sound: sound, vibrate: vibrate);
        }
      }
    } else if (repeat && _waiting && _ticks % 4 == 0) {
      // Remind every ~30 s while a new request is still waiting for someone.
      if (front) {
        await ring();
      } else {
        await BackgroundAlerts.notify(
            'Guest request waiting', '$_open request(s) not handled yet',
            sound: sound, vibrate: vibrate);
      }
    }
  }
}
