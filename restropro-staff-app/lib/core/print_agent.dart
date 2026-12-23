import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

/// One print job the tablet handled, for the status list.
class AgentJob {
  final String label;
  final String printer;
  final bool ok;
  final String? error;
  final DateTime at;
  AgentJob(this.label, this.printer, this.ok, this.error) : at = DateTime.now();
}

/// Lets this tablet act as the restaurant's print agent, like the PC
/// `restropro-print-agent`: it keeps a Socket.IO connection to
/// `<server>/print-agent` with an agent token, receives `print_job` events and
/// sends the ESC/POS bytes to network printers (RAW port 9100-9109) on the LAN.
class PrintAgent {
  PrintAgent._();
  static final PrintAgent instance = PrintAgent._();

  static const version = 'tablet-1.0';
  static const _kToken = 'print_agent_token';
  static const _kOn = 'print_agent_on';

  final ValueNotifier<String> status =
      ValueNotifier('off'); // off|connecting|connected|rejected|error
  final ValueNotifier<String?> lastError = ValueNotifier(null);
  final ValueNotifier<List<AgentJob>> jobs = ValueNotifier(const []);
  final ValueNotifier<List<Map<String, dynamic>>> found =
      ValueNotifier(const []);
  int printed = 0, failed = 0;

  io.Socket? _socket;
  String? _token;
  bool enabled = false;
  final _recent = <String>[];
  final _queues = <String, Future<void>>{};
  String? _scannedAt;
  Future<List<Map<String, dynamic>>>? _scanning;

  /// Server root, e.g. https://pos.allkh.app (set from the signed-in session).
  String serverUrl = '';

  String? get token => _token;
  String get tokenHint {
    final t = _token ?? '';
    return t.length <= 6 ? t : '…${t.substring(t.length - 6)}';
  }

  Future<void> load(String server) async {
    serverUrl = server;
    final p = await SharedPreferences.getInstance();
    _token = p.getString(_kToken);
    enabled = p.getBool(_kOn) ?? false;
    if (enabled && (_token ?? '').isNotEmpty) connect();
  }

  Future<void> configure({String? token, required bool on}) async {
    final p = await SharedPreferences.getInstance();
    if (token != null) {
      _token = token.trim();
      await p.setString(_kToken, _token!);
    }
    enabled = on;
    await p.setBool(_kOn, on);
    disconnect();
    if (on && (_token ?? '').isNotEmpty) connect();
  }

  void connect() {
    if (kIsWeb) return;
    disconnect();
    status.value = 'connecting';
    final s = io.io(
      '$serverUrl/print-agent',
      io.OptionBuilder()
          .setTransports(['websocket', 'polling'])
          .setAuth({
            'token': _token,
            'hostname': 'Android tablet',
            'version': version,
          })
          .enableReconnection()
          .setReconnectionDelay(2000)
          .setReconnectionDelayMax(30000)
          .disableAutoConnect()
          .build(),
    );
    _socket = s;
    s.onConnect((_) {
      status.value = 'connected';
      lastError.value = null;
      _reportInfo();
      if (_scannedAt == null) scanNetwork().then((_) => _reportInfo());
    });
    s.onDisconnect((reason) {
      if (_socket != s) return;
      status.value = 'connecting';
      if (reason == 'io server disconnect') {
        lastError.value =
            'The server closed this connection. Another device may be using the same token.';
        Timer(const Duration(seconds: 30), () {
          if (_socket == s && enabled) s.connect();
        });
      }
    });
    s.onConnectError((err) {
      if (_socket != s) return;
      final msg = err is Map ? '${err['message']}' : '$err';
      if (msg.contains('invalid_token') || msg.contains('missing_token')) {
        status.value = 'rejected';
        lastError.value = 'The server rejected the agent token.';
        Timer(const Duration(seconds: 60), () {
          if (_socket == s && enabled) s.connect();
        });
      } else {
        status.value = 'error';
        lastError.value = msg;
      }
    });
    // With an ack the handler gets [data, ackFn].
    (dynamic, Function?) split(dynamic d) {
      if (d is List && d.isNotEmpty && d.last is Function) {
        return (d.length > 1 ? d.first : null, d.last as Function);
      }
      return (d, null);
    }

    s.on('scan_network', (d) async {
      final (_, ack) = split(d);
      try {
        final r = await scanNetwork();
        ack?.call({'ok': true, 'found': r, 'scanned_at': _scannedAt});
        _reportInfo();
      } catch (e) {
        ack?.call({'ok': false, 'error': '$e'});
      }
    });
    s.on('print_job', (d) async {
      final (job, ack) = split(d);
      final res = await _handleJob(job);
      ack?.call(res);
    });
    s.connect();
  }

  void disconnect() {
    final s = _socket;
    _socket = null;
    if (s != null) {
      s.clearListeners();
      s.dispose();
    }
    status.value = enabled ? 'connecting' : 'off';
  }

  void _reportInfo() {
    _socket?.emit('agent_info', {
      'printers': <String>[],
      'platform': 'android',
      'network_printers': found.value
          .map((p) => {'address': p['address'], 'ms': p['ms']})
          .toList(),
      'network_scanned_at': _scannedAt,
    });
  }

  Future<Map<String, dynamic>> _handleJob(dynamic job) async {
    final m = job is Map ? job : const {};
    final printer = (m['printer'] is Map ? m['printer'] : const {}) as Map;
    final id = '${m['jobId']}';
    final label = '#$id ${m['jobType'] ?? 'print'}';
    final pname = '${printer['name'] ?? printer['address'] ?? '?'}';
    if (_recent.contains(id)) return {'ok': true};
    try {
      final bytes = base64.decode('${m['payload'] ?? ''}');
      if (bytes.isEmpty) throw 'Empty print job.';
      if (printer['transport'] == 'usb') {
        throw 'USB printers are not supported on the tablet. Use a network printer.';
      }
      await printRaw('${printer['address']}', bytes);
      _recent.add(id);
      if (_recent.length > 200) _recent.removeAt(0);
      printed++;
      _record(AgentJob(label, pname, true, null));
      return {'ok': true};
    } catch (e) {
      failed++;
      _record(AgentJob(label, pname, false, '$e'));
      return {'ok': false, 'error': '$e'};
    }
  }

  void _record(AgentJob j) {
    jobs.value = [j, ...jobs.value].take(30).toList();
  }

  @visibleForTesting
  static bool allowLoopback = false;

  /// Validates like the PC agent: private IPv4 only, port 9100-9109.
  static ({String host, int port}) parseTarget(String address) {
    final parts = address.trim().split(':');
    if (parts.length > 2) throw 'Invalid printer address "$address".';
    final host = parts[0].trim();
    final port = parts.length == 2 ? int.tryParse(parts[1].trim()) : 9100;
    final o = host.split('.').map(int.tryParse).toList();
    if (o.length != 4 || o.any((x) => x == null || x < 0 || x > 255)) {
      throw 'Printer address "$address" must be an IPv4 address.';
    }
    final a = o[0]!, b = o[1]!;
    final private = a == 10 ||
        (a == 172 && b >= 16 && b <= 31) ||
        (a == 192 && b == 168) ||
        (a == 100 && b >= 64 && b <= 127) ||
        (allowLoopback && a == 127);
    if (!private)
      throw 'Refusing to print to $host: not a private LAN address.';
    if (port == null || port < 9100 || port > 9109) {
      throw 'Only ports 9100-9109 are allowed.';
    }
    return (host: host, port: port);
  }

  /// Sends bytes to a LAN printer, one job at a time per printer, 3 tries.
  Future<void> printRaw(String address, List<int> bytes) {
    final t = parseTarget(address);
    final key = '${t.host}:${t.port}';
    final prev = _queues[key] ?? Future.value();
    final next = prev.catchError((_) {}).then((_) async {
      Object? last;
      for (var i = 0; i < 3; i++) {
        try {
          return await _send(t.host, t.port, bytes);
        } catch (e) {
          last = e;
          await Future.delayed(const Duration(milliseconds: 500));
        }
      }
      throw last!;
    });
    _queues[key] = next;
    return next;
  }

  static Future<void> _send(String host, int port, List<int> bytes) async {
    Socket s;
    try {
      s = await Socket.connect(host, port, timeout: const Duration(seconds: 5));
    } on SocketException catch (e) {
      throw 'Printer $host:$port not reachable (${e.osError?.message ?? e.message}). Check it is on and on this Wi-Fi.';
    }
    try {
      s.add(bytes);
      await s.flush();
      // Let slow LAN printers read the whole buffer before closing.
      await Future.delayed(Duration(
          milliseconds: (300 + bytes.length / 40).clamp(300, 8000).round()));
    } finally {
      await s.close();
      s.destroy();
    }
  }

  /// A small ESC/POS test page.
  Future<void> testPrint(String address) {
    final b = BytesBuilder()
      ..add([0x1b, 0x40, 0x1b, 0x61, 1, 0x1d, 0x21, 0x11])
      ..add(utf8.encode('TEST PRINT\n'))
      ..add([0x1d, 0x21, 0x00])
      ..add(utf8.encode(
          'POS AllKh tablet print agent\n$address\n${DateTime.now()}\n\n\n\n'))
      ..add([0x1d, 0x56, 0x42, 0x00]);
    return printRaw(address, b.toBytes());
  }

  Future<void> openDrawer(String address) =>
      printRaw(address, [0x1b, 0x40, 0x1b, 0x70, 0x00, 0x19, 0xfa]);

  /// Finds devices with port 9100 open on this tablet's /24 networks.
  Future<List<Map<String, dynamic>>> scanNetwork() =>
      _scanning ??= _scan().whenComplete(() => _scanning = null);

  Future<List<Map<String, dynamic>>> _scan() async {
    final hosts = <String>[];
    for (final ni
        in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
      for (final a in ni.addresses) {
        final o = a.address.split('.');
        try {
          parseTarget(a.address);
        } catch (_) {
          continue;
        }
        final base = '${o[0]}.${o[1]}.${o[2]}';
        for (var i = 1; i < 255; i++) {
          final h = '$base.$i';
          if (h != a.address && !hosts.contains(h)) hosts.add(h);
        }
      }
    }
    final out = <Map<String, dynamic>>[];
    for (var i = 0; i < hosts.length; i += 64) {
      await Future.wait(hosts.skip(i).take(64).map((h) async {
        final sw = Stopwatch()..start();
        try {
          final s = await Socket.connect(h, 9100,
              timeout: const Duration(milliseconds: 600));
          s.destroy();
          out.add({'address': '$h:9100', 'ms': sw.elapsedMilliseconds});
        } catch (_) {}
      }));
    }
    out.sort((a, b) => _ipNum(a['address']).compareTo(_ipNum(b['address'])));
    found.value = out;
    _scannedAt = DateTime.now().toUtc().toIso8601String();
    return out;
  }

  static int _ipNum(String addr) => addr
      .split(':')
      .first
      .split('.')
      .fold(0, (s, p) => s * 256 + (int.tryParse(p) ?? 0));
}
