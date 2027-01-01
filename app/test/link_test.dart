import 'package:coco_pay/api/api_client.dart';
import 'package:coco_pay/demo.dart';
import 'package:coco_pay/link/link_screen.dart';
import 'package:coco_pay/link/session.dart';
import 'package:coco_pay/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

void main() {
  const code = PairCode('https://pay.example.com', 'ABCDEFGH23');
  const saved = '{"server":"https://old.example.com","key":"dk_old","store":"القديم"}';
  Map<String, Object Function(Map<String, dynamic>)> server() => {
        'POST /v1/device/pair/check': (_) => {'store': 'متجر النور'},
        'POST /v1/device/pair': (_) => {'id': '1', 'key': 'dk_new', 'store': 'متجر النور'},
      };

  test('the QR and the button carry the same code', () {
    for (final text in ['https://pay.example.com/pair#ABCDEFGH23', ' cocopay://pair?server=https%3A%2F%2Fpay.example.com&code=ABCDEFGH23\n']) {
      final c = PairCode.parse(text)!;
      expect((c.server, c.code), ('https://pay.example.com', 'ABCDEFGH23'), reason: text);
    }
    expect(PairCode.parse('https://example.com/shop/pair#ABCDEFGH23')!.server, 'https://example.com/shop');
    for (final text in ['', 'hello', 'https://pay.example.com/pair', 'https://pay.example.com/other#ABCDEFGH23', 'http://pay.example.com/pair#ABCDEFGH23', 'cocopay://pair?code=ABCDEFGH23']) {
      expect(PairCode.parse(text), isNull, reason: text);
    }
  });

  test('linking keeps the phone key and leaves the other store with all it read', () async {
    SharedPreferences.setMockInitialValues({'coco_senders': ['VF-Cash'], 'coco_transfers': '[]', 'coco_sms_seen': 5});
    final stored = {'coco_link': saved};
    final phone = mockPhone(stored);
    final apis = <FakeApi>[];
    final session = Session(client: (s, k) {
      apis.add(FakeApi(server(), server: s, key: k));
      return apis.last;
    });
    await session.restore();
    expect(session.link!.store, 'القديم');
    await session.pair(code);
    expect(session.link!.key, 'dk_new');
    expect(stored['coco_link'], contains('dk_new'));
    expect(session.setup.senders, isEmpty);
    expect((await SharedPreferences.getInstance()).containsKey('coco_sms_seen'), isFalse);
    final left = apis.firstWhere((a) => a.calls.any((c) => c.$1 == 'DELETE /v1/device'));
    expect((left.server, left.key), ('https://old.example.com', 'dk_old'));
    expect(apis.expand((a) => a.calls).firstWhere((c) => c.$1 == 'POST /v1/device/pair').$2, {'code': 'ABCDEFGH23', 'name': 'Samsung A15'});
    expect(phone.map((c) => c.method), containsAllInOrder(['startService', 'stopService', 'startService']));
  });

  test('the store is told at once of a permission given and of the senders chosen', () async {
    SharedPreferences.setMockInitialValues({});
    final phone = mockPhone({'coco_link': saved});
    var allowed = 0;
    mockChannel('flutter.baseflow.com/permissions/methods', (_) async => allowed);
    int told() => phone.where((c) => c.method == 'kick').length;
    final session = Session(client: (s, k) => FakeApi(server(), server: s, key: k));
    await session.setup.chooseSenders(['VF-Cash']);
    await session.perms.refresh();
    expect(told(), 0, reason: 'no store yet');
    await session.restore();
    await pumpEventQueue();
    allowed = 1; // given in the phone's settings, then back to the app
    var before = told();
    await session.check();
    await pumpEventQueue();
    expect(session.perms.allGranted, isTrue);
    expect(told(), greaterThan(before));
    before = told();
    await session.setup.chooseSenders(['VF-Cash', 'InstaPay']);
    expect(told(), greaterThan(before));
    // The choice is on the phone before the reader is woken to report it.
    expect(phone.lastIndexWhere((c) => c.method == 'setSenders'), lessThan(phone.lastIndexWhere((c) => c.method == 'kick')));
  });

  test('a refused code keeps the store that is linked', () async {
    SharedPreferences.setMockInitialValues({'coco_senders': ['VF-Cash']});
    mockPhone({'coco_link': saved});
    final session = Session(client: (s, k) => FakeApi({'POST /v1/device/pair': (_) => ApiError('bad_code')}, server: s, key: k));
    await session.restore();
    await expectLater(session.pair(code), throwsA(isA<ApiError>()));
    expect(session.link!.store, 'القديم');
    expect(session.setup.senders, ['VF-Cash']);
  });

  test('a phone the store removed is unlinked; without internet it stays', () async {
    SharedPreferences.setMockInitialValues({});
    final stored = {'coco_link': saved};
    mockPhone(stored);
    var answer = ApiError('network');
    final session = Session(client: (s, k) => FakeApi({'GET /v1/device/transfers': (_) => answer}, server: s, key: k));
    await session.restore();
    await session.check();
    expect(session.link, isNotNull);
    answer = ApiError('unauthorized');
    await session.check();
    expect(session.link, isNull);
    expect(stored, isEmpty);
  });

  testWidgets('a phone linked from inside the trial opens afresh, on its permissions', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(500, 2400);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    mockPhone({'coco_link': '{"server":"$demoServer","key":"trial","store":""}'});
    mockChannel('dev.fluttercommunity.plus/connectivity', (_) async => ['wifi']);
    mockChannel('dev.fluttercommunity.plus/connectivity_status', (_) async => null);
    mockChannel('flutter.baseflow.com/permissions/methods', (_) async => 0);
    final session = Session(client: (s, k) => FakeApi(server(), server: s, key: k));
    await session.restore();
    await tester.pumpWidget(CocoPayApp(session: session, showIntro: false));
    await tester.pumpAndSettle();
    expect(find.text('جرّب رسالة مثال'), findsOneWidget);
    await session.pair(code);
    await tester.pumpAndSettle();
    expect(find.text('صلاحيات مطلوبة'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  }, timeout: const Timeout(Duration(seconds: 60)));

  testWidgets('the merchant is asked with the store and the server before linking', (tester) async {
    SharedPreferences.setMockInitialValues({});
    mockPhone({});
    final session = Session(client: (s, k) => FakeApi(server(), server: s, key: k));
    late BuildContext context;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) {
      context = c;
      return const Scaffold();
    })));
    final done = confirmLink(context, session, code);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('متجر النور'), findsOneWidget);
    expect(find.textContaining('pay.example.com'), findsOneWidget);
    expect(session.link, isNull);
    await tester.tap(find.text('ربط الهاتف'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await done;
    expect(session.link!.store, 'متجر النور');
  });
}
