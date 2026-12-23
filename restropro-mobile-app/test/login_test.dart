import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:restropro_mobile_app/models/order_models.dart';
import 'package:restropro_mobile_app/providers/app_providers.dart';
import 'package:restropro_mobile_app/screens/login_screen.dart';
import 'package:restropro_mobile_app/services/api_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeApi extends MobileApiClient {
  String? askedFor;

  @override
  Future<OtpRequest> requestOtp(String phone) async {
    askedFor = phone;
    return OtpRequest.fromJson({'channel': 'telegram', 'resendInSeconds': 60});
  }

  @override
  Future<({String token, CustomerProfile customer})> verifyOtp({required String phone, required String code}) async {
    if (code != '123456') throw ApiException('Incorrect verification code. Please try again.');
    return (token: 't', customer: CustomerProfile(phone: phone, name: 'Mobile Customer'));
  }

  @override
  Future<({String token, CustomerProfile customer})> updateName(String name) async =>
      (token: 't2', customer: CustomerProfile(phone: askedFor!, name: name));
}

void main() {
  testWidgets('phone, wrong code, right code, name', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    final api = _FakeApi();
    final prefs = await SharedPreferences.getInstance();
    bool? result;
    await tester.pumpWidget(ProviderScope(
      overrides: [prefsProvider.overrideWithValue(prefs), apiClientProvider.overrideWithValue(api)],
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await signIn(context),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // Typing goes to whichever field has the focus, as it does on a phone.
    Future<void> type(String text) async {
      tester.testTextInput.enterText(text);
      await tester.pumpAndSettle();
    }

    await type('012 345 678');
    await tester.tap(find.text('Send code'));
    await tester.pumpAndSettle();
    expect(api.askedFor, '+85512345678');
    expect(find.text('Check Telegram'), findsOneWidget);

    await type('000000');
    expect(find.text('Incorrect verification code. Please try again.'), findsOneWidget);

    await type('123456');
    expect(find.text('What should we call you?'), findsOneWidget);

    await type('Sokha');
    await tester.tap(find.text('Save name'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });
}
