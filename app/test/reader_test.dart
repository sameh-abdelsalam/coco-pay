import 'dart:convert';
import 'dart:io';

import 'package:coco_pay/api/api_client.dart';
import 'package:coco_pay/reader/background.dart';
import 'package:coco_pay/reader/receipts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

const received = 'تم استلام مبلغ 450.00 جنيه من 01012345678 احمد علي. رقم العملية 012345678901 رصيدك الحالي 1,250.50 جنيه';

Receipt waiting(String id) =>
    Receipt(id: id, sender: 'VF-Cash', amountPiasters: 45000, last4: const ['8901'], receivedAt: DateTime.utc(2027), state: ReceiptState.waiting);

void main() {
  test('a transfer keeps the amount and the last digits, never the message', () {
    final log = ReceiptLog();
    final reader = Reader(client: () async => null);
    reader.take(log, 'VF-Cash', received, DateTime.utc(2027));
    reader.take(log, 'VF-Cash', received, DateTime.utc(2027, 2)); // the same message, read again
    final r = log.receipts.single;
    expect((r.amountPiasters, r.last4.join(), r.state), (45000, '8901', ReceiptState.waiting));
    expect('${r.toJson()}', isNot(contains('احمد')));
    expect('${r.toJson()}', isNot(contains('012345678901')));
    expect('${r.toJson()}', isNot(contains('01012345678')));
    final back = Receipt.fromJson(r.toJson());
    expect((back.id, back.amountPiasters, back.last4.join(), back.fromLast4, back.state), (r.id, 45000, '8901', '5678', ReceiptState.waiting));
  });

  test('a balance asks nothing, an unclear receipt is kept but never sent', () async {
    final log = ReceiptLog();
    final api = FakeApi({});
    final reader = Reader(client: () async => api);
    reader.take(log, 'VF-Cash', 'رصيد حسابك الحالي 123.45 جنيه', DateTime.utc(2027));
    expect(log.receipts, isEmpty);
    reader.take(log, 'VF-Cash', 'تم استلام مبلغ 450 جنيه ومبلغ 300 جنيه. رقم العملية 012345678901', DateTime.utc(2027));
    expect(log.receipts.single.state, ReceiptState.unclear);
    await reader.send(log);
    expect(api.calls.map((c) => c.$1), isNot(contains('POST /v1/device/transfers')));
    expect(api.calls.last.$2['unclear'], 1);
  });

  test('sent, then matched when the customer writes the number', () async {
    Object? paid;
    final api = FakeApi({
      'POST /v1/device/transfers': (b) => {'id': b['id'], 'payment_id': null},
      'GET /v1/device/transfers': (_) => {
            'data': [
              {'id': 'a', 'payment_id': paid, 'label': 'طلب OR-1001'},
            ],
          },
    });
    final log = ReceiptLog()..receipts = [waiting('a')];
    final reader = Reader(client: () async => api);
    expect(await reader.send(log), isNull);
    expect(log.receipts.single.state, ReceiptState.sent);
    expect(api.calls.first.$2, {'id': 'a', 'amount': 45000, 'last4': ['8901'], 'sender': 'VF-Cash', 'received_at': '2027-01-01T00:00:00.000Z'});
    paid = 'p1';
    await reader.send(log);
    expect((log.receipts.single.state, log.receipts.single.label), (ReceiptState.matched, 'طلب OR-1001'));
    expect(api.calls.where((c) => c.$1.startsWith('POST')), hasLength(1));
  });

  test('without the server everything waits; one transfer it will never take does not hold the rest', () async {
    var error = ApiError('network');
    final api = FakeApi({'POST /v1/device/transfers': (b) => b['id'] == 'a' || error.code != 'invalid' ? error : {'id': b['id'], 'payment_id': null}});
    final log = ReceiptLog()..receipts = [waiting('a'), waiting('b')];
    final reader = Reader(client: () async => api);
    expect((await reader.send(log))!.code, 'network');
    expect(api.calls, hasLength(1));
    expect(log.receipts.every((r) => r.state == ReceiptState.waiting), isTrue);
    error = ApiError('invalid', status: 422);
    api.answers['GET /v1/device/transfers'] = (_) => {'data': []};
    await reader.send(log);
    expect(log.receipts.map((r) => r.state), [ReceiptState.failed, ReceiptState.sent]);
  });

  test('a pass saves what it read before the queue lets it go, and reads what was missed', () async {
    SharedPreferences.setMockInitialValues({'coco_senders': ['VF-Cash']});
    final asked = <String>[];
    var savedAtDrop = '';
    List<Map> inbox = [], missed = [];
    mockChannel('coco/bg', (call) async {
      asked.add(call.method);
      switch (call.method) {
        case 'readInbox':
          return inbox;
        case 'dropInbox':
          expect((call.arguments as Map)['ids'], ['m1']);
          savedAtDrop = (await SharedPreferences.getInstance()).getString('coco_transfers') ?? '';
          inbox = [];
        case 'smsSince':
          return missed;
      }
      return null;
    });
    Map sms(String id, String ref, {String from = 'VF-Cash'}) =>
        {'id': id, 'address': from, 'body': received.replaceFirst('012345678901', ref), 'date': DateTime.now().millisecondsSinceEpoch};
    final reader = Reader(client: () async => null);
    inbox = [sms('m1', '012345678901')];
    await reader.run();
    expect(savedAtDrop, contains('8901'));
    expect(asked, isNot(contains('smsSince'))); // the first pass reads nothing older than the linking
    missed = [sms('', '012345678901'), sms('', '999988887777'), sms('', '111122223333', from: 'Friend')];
    await reader.run();
    expect((await ReceiptLog.load()).receipts.expand((r) => r.last4), unorderedEquals(['8901', '7777']));
  });

  test('a transfer the server did not take is sent again soon, by itself', () async {
    SharedPreferences.setMockInitialValues({'coco_senders': ['VF-Cash'], 'coco_transfers': jsonEncode([waiting('a').toJson()])});
    mockChannel('coco/bg', (_) async => null);
    var tries = 0;
    final api = FakeApi({
      'POST /v1/device/transfers': (b) => ++tries == 1 ? ApiError('network') : {'id': b['id'], 'payment_id': 'p1'},
    });
    await Reader(client: () async => api, retryAfter: Duration.zero).run();
    expect((await ReceiptLog.load()).receipts.single.state, ReceiptState.waiting);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect((await ReceiptLog.load()).receipts.single.state, ReceiptState.matched);
    expect(tries, 2);
  });

  test("the phone's report is sent again soon when it fails, but not for ever", () async {
    SharedPreferences.setMockInitialValues({'coco_senders': ['VF-Cash']});
    mockChannel('coco/bg', (_) async => null);
    mockChannel('flutter.baseflow.com/permissions/methods', (_) async => 1);
    for (final (fails, sent) in [(1, 2), (100, 4)]) {
      var tries = 0;
      final api = FakeApi({'PUT /v1/device/health': (_) => ++tries <= fails ? ApiError('network') : {'saved': true}});
      await Reader(client: () async => api, retryAfter: Duration.zero).run();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(tries, sent);
      expect(api.calls.last.$2, containsPair('sms', true));
      expect(api.calls.last.$2, containsPair('senders', 1));
    }
  });

  test('one damaged saved entry does not stop the log loading', () async {
    SharedPreferences.setMockInitialValues({
      'coco_transfers': '[{"id":"a","sender":"VF-Cash","amount":45000,"last4":["8901"],"receivedAt":"2026-12-12T10:00:00Z","state":"waiting"},{"sender":1},"junk"]',
    });
    expect((await ReceiptLog.load()).receipts.single.id, 'a');
  });

  test('amounts as shown', () {
    expect([45050, 45005, 45000, 125050].map(formatAmount), ['450.50', '450.05', '450', '1,250.50']);
  });

  test('the search finds a transfer by amount, digits or order, Arabic digits too', () {
    final all = [
      waiting('a').moved(ReceiptState.matched, label: 'OR-1001'),
      Receipt(id: 'b', sender: 'InstaPay', amountPiasters: 125000, last4: const ['4561'], receivedAt: DateTime.utc(2027), state: ReceiptState.sent),
    ];
    expect(findReceipts(all, ''), hasLength(2));
    for (final q in ['1250', '1,250', '١٢٥٠', ' 4561 ', 'insta']) {
      expect(findReceipts(all, q).single.id, 'b', reason: q);
    }
    expect(findReceipts(all, 'or-1001').single.id, 'a');
    expect(findReceipts(all, '999'), isEmpty);
  });

  test('the version sent to the server is the one built', () {
    expect(File('pubspec.yaml').readAsStringSync(), contains('version: $appVersion+'));
  });
}
