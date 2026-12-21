import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api.dart';
import '../core/app_config.dart';

enum StaffMode { cashier, waiter }

/// Signed-in staff member, their permissions and the chosen working mode.
class Session extends ChangeNotifier {
  Session() : api = Api(baseUrl: AppConfig.defaultApiBaseUrl) {
    api.onTokenRefreshed = (t) => _storage.write(key: 'accessToken', value: t);
    api.onSessionExpired = () => signOut();
  }

  final Api api;
  final _storage = const FlutterSecureStorage();

  bool ready = false;
  String? username;
  String? name;
  String? role;
  Set<String> scopes = {};
  StaffMode? mode;

  bool get isSignedIn => api.accessToken != null && username != null;
  bool get isAdmin => role == 'admin' || role == 'group_owner';
  bool get canCashier => isAdmin || scopes.contains('POS');
  bool get canWaiter =>
      isAdmin || scopes.contains('WAITER') || scopes.contains('POS');

  /// Placing orders goes through /pos/create-order, which needs the POS scope.
  bool get canTakeOrders => isAdmin || scopes.contains('POS');

  /// Managers (store settings access) may edit the floor layout.
  bool get canEditLayout => isAdmin || scopes.contains('SETTINGS');

  String get serverUrl => api.baseUrl;

  Future<void> restore() async {
    final prefs = await SharedPreferences.getInstance();
    api.setBaseUrl(prefs.getString('serverUrl') ?? AppConfig.defaultApiBaseUrl);
    final rid = prefs.getInt('registerId');
    api.registerId = rid;
    api.accessToken = await _storage.read(key: 'accessToken');
    api.refreshToken = await _storage.read(key: 'refreshToken');
    username = prefs.getString('username');
    name = prefs.getString('name');
    role = prefs.getString('role');
    scopes = (prefs.getStringList('scopes') ?? []).toSet();
    final m = prefs.getString('mode');
    mode = StaffMode.values.where((e) => e.name == m).firstOrNull;
    if (mode != null && !_allowed(mode!)) mode = null;
    ready = true;
    notifyListeners();
  }

  bool _allowed(StaffMode m) => m == StaffMode.cashier ? canCashier : canWaiter;

  Future<void> setServerUrl(String url) async {
    api.setBaseUrl(url);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('serverUrl', api.baseUrl);
    notifyListeners();
  }

  Future<void> signIn(String user, String password,
      {String? managerPin}) async {
    final res = await api.post('/auth/signin', {
      'username': user.trim(),
      'password': password,
      if (managerPin != null && managerPin.isNotEmpty)
        'manager_pin': managerPin,
    });
    final u = Map<String, dynamic>.from(res['user'] ?? {});
    api.accessToken = res['accessToken'] as String?;
    api.refreshToken = res['refreshToken'] as String?;
    username = (u['username'] ?? user).toString();
    name = u['name']?.toString();
    role = u['role']?.toString();
    scopes = (u['scope'] ?? '')
        .toString()
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toSet();

    if (!canCashier && !canWaiter) {
      await signOut();
      throw ApiException(
          'This account has no POS or Waiter permission. Ask your manager to add it in Settings → Users.');
    }

    mode = canCashier && !canWaiter
        ? StaffMode.cashier
        : (!canCashier ? StaffMode.waiter : null);

    await _storage.write(key: 'accessToken', value: api.accessToken);
    await _storage.write(key: 'refreshToken', value: api.refreshToken);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('username', username!);
    await prefs.setString('name', name ?? '');
    await prefs.setString('role', role ?? '');
    await prefs.setStringList('scopes', scopes.toList());
    await _saveMode(prefs);
    notifyListeners();
  }

  int? get registerId => api.registerId;

  /// The till this device takes payments for (sent as X-Register-Id).
  Future<void> setRegister(int? id) async {
    api.registerId = id;
    final prefs = await SharedPreferences.getInstance();
    if (id == null) {
      await prefs.remove('registerId');
    } else {
      await prefs.setInt('registerId', id);
    }
    notifyListeners();
  }

  Future<void> chooseMode(StaffMode? m) async {
    mode = m;
    await _saveMode(await SharedPreferences.getInstance());
    notifyListeners();
  }

  Future<void> _saveMode(SharedPreferences prefs) async {
    if (mode == null) {
      await prefs.remove('mode');
    } else {
      await prefs.setString('mode', mode!.name);
    }
  }

  Future<void> signOut() async {
    final hadSession = api.accessToken != null;
    if (hadSession) {
      try {
        await api.post('/auth/signout', {'refreshToken': api.refreshToken});
      } catch (_) {}
    }
    api.accessToken = null;
    api.refreshToken = null;
    username = null;
    mode = null;
    await _storage.deleteAll();
    final prefs = await SharedPreferences.getInstance();
    for (final k in ['username', 'name', 'role', 'scopes', 'mode']) {
      await prefs.remove(k);
    }
    notifyListeners();
  }
}
