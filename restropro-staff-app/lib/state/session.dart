import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api.dart';
import '../core/app_config.dart';

enum StaffMode { cashier, waiter, kitchen }

/// Signed-in staff member, their permissions and the chosen working mode.
class Session extends ChangeNotifier {
  Session() : api = Api(baseUrl: AppConfig.defaultApiBaseUrl) {
    api.onTokenRefreshed = (t) {
      _storage.write(key: 'accessToken', value: t);
      _saveProfile();
    };
    api.onSessionExpired = () => signOut();
  }

  final Api api;
  final _storage = const FlutterSecureStorage();

  bool ready = false;

  /// Staff who signed in on this tablet and can switch back in with a PIN.
  List<StaffProfile> profiles = [];

  /// Locked: the staff picker / PIN pad is showing.
  bool locked = false;

  /// The password screen was asked for from the staff picker.
  bool wantPassword = false;

  /// Lock after this many idle minutes (0 = never).
  int autoLockMinutes = 0;

  StaffProfile? get me =>
      profiles.where((p) => p.username == username).firstOrNull;
  bool get hasPin => me?.pinHash != null;

  /// Owner view needs the Dashboard permission (admins always).
  bool get canSeeOwner => isAdmin || scopes.contains('DASHBOARD');

  /// Managers can approve voids, refunds and big discounts themselves.
  bool get isManager => isAdmin || scopes.contains('SETTINGS');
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

  /// Kitchen screen (GET /kitchen needs KITCHEN or KITCHEN_DISPLAY).
  bool get canKitchen =>
      isAdmin ||
      scopes.contains('KITCHEN') ||
      scopes.contains('KITCHEN_DISPLAY');

  List<StaffMode> get availableModes => [
        if (canCashier) StaffMode.cashier,
        if (canWaiter) StaffMode.waiter,
        if (canKitchen) StaffMode.kitchen,
      ];

  /// Placing orders goes through /pos/create-order, which needs the POS scope.
  bool get canTakeOrders => isAdmin || scopes.contains('POS');

  /// Managers (store settings access) may edit the floor layout.
  bool get canEditLayout => isAdmin || scopes.contains('SETTINGS');

  String get serverUrl => api.baseUrl;

  /// A saved secret, or null when this device can no longer decrypt it (for
  /// example after Android restored a backup without its key). The unreadable
  /// value is dropped, so staff just sign in again; nothing else is touched.
  Future<String?> _readSecret(String key) async {
    try {
      return await _storage.read(key: key);
    } on PlatformException {
      try {
        await _storage.delete(key: key);
      } on PlatformException {
        // Signing in overwrites it.
      }
      return null;
    }
  }

  Future<void> restore() async {
    final prefs = await SharedPreferences.getInstance();
    api.setBaseUrl(prefs.getString('serverUrl') ?? AppConfig.defaultApiBaseUrl);
    final rid = prefs.getInt('registerId');
    api.registerId = rid;
    api.accessToken = await _readSecret('accessToken');
    api.refreshToken = await _readSecret('refreshToken');
    username = prefs.getString('username');
    name = prefs.getString('name');
    role = prefs.getString('role');
    scopes = (prefs.getStringList('scopes') ?? []).toSet();
    final m = prefs.getString('mode');
    mode = StaffMode.values.where((e) => e.name == m).firstOrNull;
    if (mode != null && !_allowed(mode!)) mode = null;
    autoLockMinutes = prefs.getInt('autoLockMinutes') ?? 0;
    try {
      final raw = await _readSecret('staffProfiles');
      profiles = raw == null
          ? []
          : (jsonDecode(raw) as List)
              .map((e) => StaffProfile.fromJson(Map<String, dynamic>.from(e)))
              .toList();
    } catch (_) {
      profiles = [];
    }
    locked = isSignedIn && profiles.length > 1 && autoLockMinutes > 0;
    ready = true;
    notifyListeners();
  }

  bool _allowed(StaffMode m) => switch (m) {
        StaffMode.cashier => canCashier,
        StaffMode.waiter => canWaiter,
        StaffMode.kitchen => canKitchen,
      };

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

    if (availableModes.isEmpty) {
      await signOut();
      throw ApiException(
          'This account has no POS, Waiter or Kitchen permission. Ask your manager to add it in Settings → Users.');
    }

    // One possible mode: go straight in; otherwise the picker asks.
    final modes = availableModes;
    mode = modes.length == 1 ? modes.first : null;

    await _storage.write(key: 'accessToken', value: api.accessToken);
    await _storage.write(key: 'refreshToken', value: api.refreshToken);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('username', username!);
    await prefs.setString('name', name ?? '');
    await prefs.setString('role', role ?? '');
    await prefs.setStringList('scopes', scopes.toList());
    await _saveMode(prefs);
    locked = false;
    wantPassword = false;
    await _saveProfile();
    notifyListeners();
  }

  // ── Staff PIN switching ──────────────────────────────────

  static String _hash(String user, String pin) =>
      sha256.convert(utf8.encode('bongpos:$user:$pin')).toString();

  Future<void> _persistProfiles() => _storage.write(
      key: 'staffProfiles',
      value: jsonEncode(profiles.map((p) => p.toJson()).toList()));

  Future<void> _saveProfile() async {
    if (username == null || api.accessToken == null) return;
    final old = me;
    final p = StaffProfile(
      username: username!,
      name: name,
      role: role,
      scopes: scopes.toList(),
      mode: mode?.name,
      accessToken: api.accessToken,
      refreshToken: api.refreshToken,
      pinHash: old?.pinHash,
    );
    profiles = [p, ...profiles.where((x) => x.username != username)];
    await _persistProfiles();
  }

  /// Saves this person's PIN on the tablet and on the server (the server
  /// uses the same Quick PIN for manager approvals).
  Future<void> setPin(String pin) async {
    await api.post('/shift-roster/user/pin', {'pin': pin});
    final m = me;
    if (m == null) await _saveProfile();
    me!.pinHash = _hash(username!, pin);
    await _persistProfiles();
    notifyListeners();
  }

  Future<void> setAutoLock(int minutes) async {
    autoLockMinutes = minutes;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('autoLockMinutes', minutes);
    notifyListeners();
  }

  void lock() {
    if (profiles.isEmpty) return;
    locked = true;
    notifyListeners();
  }

  /// Checks the PIN and switches the tablet to that person.
  Future<bool> unlock(StaffProfile p, String pin) async {
    if (p.pinHash == null || p.pinHash != _hash(p.username, pin)) return false;
    await _saveProfile();
    api.accessToken = p.accessToken;
    api.refreshToken = p.refreshToken;
    username = p.username;
    name = p.name;
    role = p.role;
    scopes = p.scopes.toSet();
    mode = StaffMode.values.where((e) => e.name == p.mode).firstOrNull;
    if (mode != null && !_allowed(mode!)) mode = null;
    await _storage.write(key: 'accessToken', value: api.accessToken);
    await _storage.write(key: 'refreshToken', value: api.refreshToken);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('username', username!);
    await prefs.setString('name', name ?? '');
    await prefs.setString('role', role ?? '');
    await prefs.setStringList('scopes', scopes.toList());
    await _saveMode(prefs);
    locked = false;
    notifyListeners();
    return true;
  }

  /// Removes a person from this tablet (they sign in with a password next time).
  Future<void> forget(String user) async {
    profiles = profiles.where((p) => p.username != user).toList();
    await _persistProfiles();
    notifyListeners();
  }

  /// Show the password screen to add another person, keeping the others.
  void addPerson() {
    _saveProfile();
    api.accessToken = null;
    api.refreshToken = null;
    username = null;
    mode = null;
    locked = false;
    wantPassword = true;
    notifyListeners();
  }

  void backToStaff() {
    wantPassword = false;
    locked = profiles.isNotEmpty;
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
    await _saveProfile();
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
    final who = username;
    if (hadSession) {
      try {
        await api.post('/auth/signout', {'refreshToken': api.refreshToken});
      } catch (_) {}
    }
    api.accessToken = null;
    api.refreshToken = null;
    username = null;
    mode = null;
    if (who != null) {
      profiles = profiles.where((p) => p.username != who).toList();
    }
    await _storage.delete(key: 'accessToken');
    await _storage.delete(key: 'refreshToken');
    await _persistProfiles();
    locked = profiles.isNotEmpty;
    final prefs = await SharedPreferences.getInstance();
    for (final k in ['username', 'name', 'role', 'scopes', 'mode']) {
      await prefs.remove(k);
    }
    notifyListeners();
  }
}

class StaffProfile {
  StaffProfile({
    required this.username,
    this.name,
    this.role,
    this.scopes = const [],
    this.mode,
    this.accessToken,
    this.refreshToken,
    this.pinHash,
  });
  final String username;
  final String? name;
  final String? role;
  final List<String> scopes;
  final String? mode;
  final String? accessToken;
  final String? refreshToken;
  String? pinHash;

  String get display => (name?.isNotEmpty == true) ? name! : username;

  Map<String, dynamic> toJson() => {
        'username': username,
        'name': name,
        'role': role,
        'scopes': scopes,
        'mode': mode,
        'accessToken': accessToken,
        'refreshToken': refreshToken,
        'pinHash': pinHash,
      };

  factory StaffProfile.fromJson(Map<String, dynamic> j) => StaffProfile(
        username: '${j['username']}',
        name: j['name']?.toString(),
        role: j['role']?.toString(),
        scopes: ((j['scopes'] as List?) ?? []).map((e) => '$e').toList(),
        mode: j['mode']?.toString(),
        accessToken: j['accessToken']?.toString(),
        refreshToken: j['refreshToken']?.toString(),
        pinHash: j['pinHash']?.toString(),
      );
}
