import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:restropro_staff_app/core/api.dart';
import 'package:restropro_staff_app/core/staff_api.dart';
import 'package:restropro_staff_app/models/menu.dart';
import 'package:restropro_staff_app/screens/payment_screen.dart';
import 'package:restropro_staff_app/state/pos_data.dart';
import 'package:restropro_staff_app/state/session.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The bill loads; paying answers with [payError] every time.
class FakeApi extends Api {
  FakeApi(this.payError) : super(baseUrl: 'http://test');
  final ApiException payError;
  final payments = <Map>[];

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async => {};

  @override
  Future<dynamic> post(String path, [Object? data]) async {
    if (path == '/orders/complete-order-payment-summary') {
      return {
        'subtotal': 6.5,
        'taxTotal': 0,
        'serviceChargeTotal': 0,
        'total': 6.5,
        'orders': []
      };
    }
    if (path == '/orders/complete-and-pay-order') {
      payments.add(data as Map);
      throw payError;
    }
    return {};
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> open(WidgetTester tester, FakeApi api) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final data = PosData(api)
      ..paymentTypes = [
        PaymentType.fromJson({'id': 1, 'title': 'Cash', 'is_active': 1})
      ];
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => Session()),
        Provider(create: (_) => StaffApi(api)),
        ChangeNotifierProvider.value(value: data),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => PaymentScreen.openOrders(
                    orderIds: const [7], label: 'T4'))),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  // The pay button spins behind the dialog, so nothing ever settles.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> pay(WidgetTester tester) async {
    await tester.tap(find.byType(FilledButton).last);
    await settle(tester);
  }

  testWidgets('a lost reply sends the very same payment again', (tester) async {
    final api = FakeApi(ApiException('No reply'));
    await open(tester, api);
    await pay(tester);
    expect(find.text('Payment not confirmed'), findsOneWidget);

    await tester.tap(find.text('Check again'));
    await settle(tester);
    expect(api.payments, hasLength(2));
    expect(api.payments[0]['clientPaymentId'], isNotEmpty);
    expect(api.payments[1], api.payments[0]);
  });

  testWidgets('a bill paid elsewhere cannot be charged again', (tester) async {
    final api = FakeApi(ApiException('Invoice 12 already exists',
        statusCode: 409, code: 'ORDER_ALREADY_PAID'));
    await open(tester, api);
    await pay(tester);
    expect(find.text('Already paid'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await settle(tester);
    expect(find.text('open'), findsOneWidget);
    expect(api.payments, hasLength(1));
  });
}
