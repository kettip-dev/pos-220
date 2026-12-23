import 'dart:async';
import 'package:socket_io_client/socket_io_client.dart' as io;
import '../config/brand_config.dart';

/// Live order status. One connection can follow orders at several branches.
class CustomerSocketService {
  io.Socket? _socket;
  final _tokens = <String>{};
  final _updates = StreamController<Map<String, dynamic>>.broadcast();

  Stream<Map<String, dynamic>> get statusUpdates => _updates.stream;

  /// Follow the orders of the customer and branch this session belongs to.
  void follow(String token) {
    if (!_tokens.add(token)) return;
    final socket = _socket ??= _connect();
    if (socket.connected) socket.emit('join_customer_online_orders', {'token': token});
  }

  io.Socket _connect() {
    final socket = io.io(
      BrandConfig.apiBaseUrl.replaceAll(RegExp(r'/$'), ''),
      io.OptionBuilder().setTransports(['websocket', 'polling']).enableForceNew().build(),
    );
    socket.onConnect((_) {
      for (final token in _tokens) {
        socket.emit('join_customer_online_orders', {'token': token});
      }
    });
    socket.on('online_order_status', (data) {
      if (data is Map) _updates.add(Map<String, dynamic>.from(data));
    });
    return socket;
  }

  void disconnect() {
    _tokens.clear();
    _socket?.dispose();
    _socket = null;
  }

  void dispose() {
    disconnect();
    _updates.close();
  }
}
