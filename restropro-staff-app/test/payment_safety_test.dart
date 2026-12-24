import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:restropro_staff_app/core/api.dart';
import 'package:restropro_staff_app/core/money.dart';
import 'package:restropro_staff_app/core/offline_queue.dart';
import 'package:restropro_staff_app/models/cart.dart';
import 'package:restropro_staff_app/models/menu.dart';
import 'package:restropro_staff_app/state/cart.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers each send with the next status: 200 is ok, null is no connection.
class FakeApi implements Api {
  FakeApi(this.answers);
  final List<int?> answers;
  final sentIds = <String>[];

  @override
  Future<dynamic> post(String path, [Object? body]) async {
    sentIds.add('${(body as Map)['clientOrderId']}');
    final a = answers.removeAt(0);
    if (a != 200) throw ApiException('error $a', statusCode: a);
    return {};
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

const paidPath = '/pos/create-order-and-invoice';

Map<String, dynamic> body(String id) => {
      'clientOrderId': id,
      'total': 12.5,
      'cart': [
        {'title': 'Fried rice', 'price': 5, 'quantity': 2},
        {'title': 'Tea', 'price': 2.5, 'quantity': 1},
      ],
    };

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<OfflineQueue> queueWith(List<int?> answers, FakeApi api) async {
    final q = OfflineQueue.forTest()..attach(api);
    await q.add(paidPath, body('a'), 'Table 1');
    return q;
  }

  for (final status in [null, 429, 502, 503, 504, 401]) {
    test('answer $status keeps the sale waiting', () async {
      final api = FakeApi([status, 200]);
      final q = await queueWith([], api);
      expect(await q.flush(), 0);
      expect(q.pending.value, 1);
      expect(q.failed.value, isEmpty);
      expect(await q.flush(), 1);
      expect(q.pending.value, 0);
      expect(api.sentIds, ['a', 'a']);
    });
  }

  test('a server error is tried several times before staff are asked',
      () async {
    final q = await queueWith(
        [], FakeApi([for (var i = 0; i < OfflineQueue.maxTries; i++) 500]));
    for (var i = 1; i < OfflineQueue.maxTries; i++) {
      await q.flush();
      expect(q.pending.value, 1);
    }
    await q.flush();
    expect(q.pending.value, 0);
    expect(q.failed.value, hasLength(1));
  });

  test('a refused sale survives a restart and retries with the same id',
      () async {
    final q = await queueWith([], FakeApi([409]));
    await q.flush();
    expect(q.failed.value, hasLength(1));

    final api = FakeApi([200]);
    final again = OfflineQueue.forTest()..attach(api);
    await again.flush();
    expect(again.failed.value, hasLength(1));
    await again.retryFailed(again.failed.value.first);
    expect(again.failed.value, isEmpty);
    expect(again.pending.value, 0);
    expect(api.sentIds, ['a']);
  });

  test('saved order shows items, amount and that it was paid', () {
    final item = jsonDecode(jsonEncode({
      'path': paidPath,
      'body': body('a'),
      'label': 'Table 1',
      'at': '2026-12-24T03:00:00Z',
      'error': 'closed',
    })) as Map<String, dynamic>;
    final o = SavedOrder(item);
    expect(o.isPaid, isTrue);
    expect(o.total, 12.5);
    expect(o.items, ['2× Fried rice', '1× Tea']);
    final unpaid = SavedOrder({...item, 'path': '/pos/create-order'});
    expect(unpaid.isPaid, isFalse);
    expect(unpaid.total, 12.5);
  });

  test('a ticket keeps its id until it changes', () {
    final cart = Cart();
    final first = cart.saleId;
    expect(cart.saleId, first);
    cart.lines.add(CartLine(
        item: MenuItem.fromJson({'id': 1, 'title': 'Tea', 'price': 1})));
    cart.notifyListeners();
    expect(cart.saleId, isNot(first));
  });

  test('change is split into whole dollars and riel', () {
    expect(splitChange(3.5, 4100, ChangeMode.mixed), (usd: 3.0, khr: 2100.0));
    expect(splitChange(3.5, 4100, ChangeMode.riel), (usd: 0.0, khr: 14400.0));
    expect(splitChange(3.5, 4100, ChangeMode.dollars), (usd: 3.5, khr: 0.0));
    expect(splitChange(5, 4100, ChangeMode.mixed), (usd: 5.0, khr: 0.0));
    expect(splitChange(0.01, 4100, ChangeMode.mixed), (usd: 0.0, khr: 0.0));
    expect(splitChange(0, 4100, ChangeMode.mixed), (usd: 0, khr: 0));
  });

  test('mixed change is never further off than one 100 riel note', () {
    for (var c = 1; c < 5000; c++) {
      final s = splitChange(c / 100, 4100, ChangeMode.mixed);
      expect((s.usd * 4100 + s.khr - c * 41).abs(), lessThanOrEqualTo(50));
    }
  });
}
