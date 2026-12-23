import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../l10n/l10n.dart';
import '../widgets/common.dart';

/// In-app updates for Android: the POS server hosts the newest APK under
/// `/staff-app/` (see scripts/release.ps1). The app reads
/// `/staff-app/latest.json` = {"build": 42, "version": "1.0.0",
/// "file": "POSAllKh-Staff-42.apk", "notes": "..."} and, when the build is
/// newer than its own, downloads the APK and opens Android's installer.
/// Same signing key every time, so the update keeps all saved data.
class Updater {
  Updater._();

  static final available = ValueNotifier<Map<String, dynamic>?>(null);
  static int? _mine;
  static DateTime? _lastCheck;

  static Future<int> currentBuild() async {
    _mine ??= int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;
    return _mine!;
  }

  /// Checks the server. Returns the newer release, or null when up to date.
  static Future<Map<String, dynamic>?> check(String serverUrl,
      {bool force = false}) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    if (!force &&
        _lastCheck != null &&
        DateTime.now().difference(_lastCheck!).inMinutes < 30) {
      return available.value;
    }
    _lastCheck = DateTime.now();
    try {
      final r = await Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 8)))
          .get('$serverUrl/staff-app/latest.json',
              queryParameters: {'t': DateTime.now().millisecondsSinceEpoch});
      final d = r.data is Map ? Map<String, dynamic>.from(r.data) : null;
      final build = int.tryParse('${d?['build']}') ?? 0;
      final mine = await currentBuild();
      available.value = d != null && build > mine ? d : null;
    } catch (_) {
      // No release folder on this server yet, or offline.
      if (force) available.value = null;
    }
    return available.value;
  }

  /// Downloads the APK with a progress dialog, then opens the installer.
  static Future<void> install(BuildContext context, String serverUrl) async {
    final rel = available.value;
    if (rel == null) return;
    final file = '${rel['file'] ?? 'POSAllKh-Staff.apk'}';
    final url = file.startsWith('http') ? file : '$serverUrl/staff-app/$file';
    final progress = ValueNotifier<double>(0);
    final cancel = CancelToken();
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Downloading update')),
        content: ValueListenableBuilder<double>(
          valueListenable: progress,
          builder: (_, v, __) =>
              Column(mainAxisSize: MainAxisSize.min, children: [
            LinearProgressIndicator(value: v > 0 ? v : null),
            const SizedBox(height: 8),
            Text('${(v * 100).round()}%'),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () {
                cancel.cancel();
                Navigator.pop(ctx);
              },
              child: Text(tr('Cancel'))),
        ],
      ),
    );
    try {
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/staff-update.apk';
      await Dio().download(url, path,
          cancelToken: cancel,
          onReceiveProgress: (got, total) =>
              progress.value = total > 0 ? got / total : 0);
      if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
      final res = await OpenFilex.open(path,
          type: 'application/vnd.android.package-archive');
      if (res.type != ResultType.done && context.mounted) {
        showMessage(
            context, '${tr('Could not open the installer.')} ${res.message}',
            error: true);
      }
    } catch (e) {
      if (e is DioException && CancelToken.isCancel(e)) return;
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).maybePop();
        showMessage(
            context, tr('Download failed. Check the Wi-Fi and try again.'),
            error: true);
      }
    }
  }
}
