import 'dart:async';
import 'package:socket_io_client/socket_io_client.dart' as io;
import '../config/brand_config.dart';

class CustomerSocketService {
  io.Socket? _socket;
  final _statusController = StreamController<Map<String, dynamic>>.broadcast();

  Stream<Map<String, dynamic>> get statusUpdates => _statusController.stream;

  void connectAndJoin({required String token, int? onlineOrderId}) {
    final base = BrandConfig.apiBaseUrl.replaceAll(RegExp(r'/$'), '');
    if (_socket == null) {
      _socket = io.io(
        base,
        io.OptionBuilder()
            .setTransports(['websocket', 'polling'])
            .enableAutoConnect()
            .enableReconnection()
            .build(),
      );

      _socket!.onConnect((_) {
        _socket!.emit('join_customer_online_orders', {
          'token': token,
          if (onlineOrderId != null) 'onlineOrderId': onlineOrderId,
        });
      });

      _socket!.on('online_order_status', (data) {
        if (data is Map) {
          _statusController.add(Map<String, dynamic>.from(data));
        }
      });
    } else if (_socket!.connected) {
      _socket!.emit('join_customer_online_orders', {
        'token': token,
        if (onlineOrderId != null) 'onlineOrderId': onlineOrderId,
      });
    } else {
      _socket!.connect();
    }
  }

  void disconnect() {
    _socket?.disconnect();
    _socket?.dispose();
    _socket = null;
  }

  void dispose() {
    disconnect();
    _statusController.close();
  }
}
