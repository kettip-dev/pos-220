import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:restropro_staff_app/state/session.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an unreadable saved sign-in opens the sign-in screen', () async {
    SharedPreferences.setMockInitialValues({
      'username': 'dara',
      'offline_orders_v1': '[{"path":"/pos/create-order"}]'
    });
    final deleted = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
            (call) async {
      if (call.method == 'read') {
        throw PlatformException(code: 'Exception', message: 'BAD_DECRYPT');
      }
      if (call.method == 'delete') deleted.add('${call.arguments['key']}');
      return null;
    });

    final session = Session();
    await session.restore();

    expect(session.ready, isTrue);
    expect(session.isSignedIn, isFalse);
    expect(session.locked, isFalse);
    expect(deleted, ['accessToken', 'refreshToken', 'staffProfiles']);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('offline_orders_v1'), isNotNull);
  });
}
