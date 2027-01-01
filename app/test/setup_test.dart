import 'package:coco_pay/setup/device.dart';
import 'package:coco_pay/setup/permissions_screen.dart';
import 'package:coco_pay/setup/senders_screen.dart';
import 'package:coco_pay/setup/setup_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

void main() {
  test('wallets and banks are recognised', () {
    SmsSender s(String a, String b) => SmsSender(address: a, lastBody: b, lastDate: DateTime(2026), count: 1);
    expect(s('VF-Cash', 'anything').likelyWallet, isTrue);
    expect(s('01099999999', 'تم استلام مبلغ 450 جنيه').likelyWallet, isTrue);
    expect(s('Talabat', 'Your order is on the way').likelyWallet, isFalse);
  });

  testWidgets('the chosen senders are saved and told to the phone side', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final told = <Object?>[];
    mockChannel('coco/device', (call) async {
      if (call.method == 'setSenders') told.add((call.arguments as Map)['senders']);
      return call.method == 'smsSenders'
          ? [
              {'address': 'Talabat', 'lastBody': 'order', 'lastDate': 9, 'count': 1},
              {'address': 'VF-Cash', 'lastBody': 'تم استلام', 'lastDate': 1, 'count': 3},
            ]
          : null;
    });
    final setup = SetupStore();
    await tester.pumpWidget(MaterialApp(home: Directionality(textDirection: TextDirection.rtl, child: SendersScreen(setup: setup))));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('VF-Cash')).dy, lessThan(tester.getTopLeft(find.text('Talabat')).dy));
    await tester.tap(find.text('VF-Cash'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton));
    await tester.pump(const Duration(milliseconds: 1300));
    await tester.pumpAndSettle();
    expect(setup.senders, ['VF-Cash']);
    expect(told, [
      ['VF-Cash'],
    ]);
  });

  testWidgets('messages are read only after a clear yes', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(400, 2000); // the test font is wider than ours: the sheet, its buttons and the page above it fit
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final context = tester.element(find.byType(Scaffold));
    for (final (answer, close) in <(bool, Future<void> Function())>[
      (true, () => tester.tap(find.text('موافق'))),
      (false, () => tester.tap(find.text('لا أوافق'))),
      (false, () => tester.tapAt(const Offset(10, 10))), // outside the sheet
    ]) {
      final said = agreeToReadMessages(context);
      await tester.pumpAndSettle();
      await close();
      await tester.pumpAndSettle();
      expect(await said, answer);
    }
    // A small phone with large letters: the words scroll, both answers stay in sight.
    tester.view.physicalSize = const Size(360, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final said = agreeToReadMessages(context);
    await tester.pumpAndSettle();
    expect(find.text('لا أوافق').hitTestable(), findsOneWidget);
    await tester.tap(find.text('موافق').hitTestable());
    await tester.pumpAndSettle();
    expect(await said, isTrue);
  }, timeout: const Timeout(Duration(seconds: 30)));
}
