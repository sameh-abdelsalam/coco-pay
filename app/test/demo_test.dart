import 'dart:convert';

import 'package:coco_pay/demo.dart';
import 'package:coco_pay/language.dart';
import 'package:coco_pay/link/session.dart';
import 'package:coco_pay/main.dart';
import 'package:coco_pay/reader/receipts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

void main() {
  tearDown(() => forcedArabic = true);

  Future<Session> open(WidgetTester tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(500, 2400);
    addTearDown(tester.view.reset);
    mockChannel('dev.fluttercommunity.plus/connectivity', (_) async => ['wifi']);
    mockChannel('dev.fluttercommunity.plus/connectivity_status', (_) async => null);
    mockChannel('flutter.baseflow.com/permissions/methods', (_) async => 0);
    final session = Session();
    await session.restore();
    await tester.pumpWidget(CocoPayApp(session: session, showIntro: false));
    await tester.pumpAndSettle();
    return session;
  }

  // What Google's reviewer does: no store, no account, an English phone.
  testWidgets('the trial reads a sample message and confirms its order, in English', (tester) async {
    forcedArabic = false;
    SharedPreferences.setMockInitialValues({});
    mockPhone({});
    final session = await open(tester);
    await tester.tap(find.text('Try the app without linking'));
    await tester.pumpAndSettle();
    expect(session.demo, isTrue);
    expect(session.link!.storeName, 'Sample store');
    forcedArabic = true;
    expect(session.link!.storeName, 'متجر تجريبي'); // the name follows the phone's language
    forcedArabic = false;
    await tester.tap(find.text('Try a sample message'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Read the message'));
    await tester.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^Order OR-\d{4} confirmed$')), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Confirmed an order (1)'), findsOneWidget);
    final words = tester.widgetList<Text>(find.byType(Text, skipOffstage: false)).map((t) => t.data ?? t.textSpan?.toPlainText() ?? '');
    expect(words.where((w) => w.contains(RegExp('[\u0600-\u06FF]'))), isEmpty, reason: 'Arabic on an English phone');

    await session.unlink();
    await tester.pumpAndSettle();
    expect(session.link, isNull);
    expect((await ReceiptLog.load()).receipts, isEmpty);
    await tester.pumpWidget(const SizedBox());
  }, timeout: const Timeout(Duration(seconds: 60)));

  test('the Arabic sample message is read too', () async {
    SharedPreferences.setMockInitialValues({});
    final at = DateTime(2027, 1, 1, 12, 0, 10);
    final r = await readDemoMessage(demoMessage(at), at);
    expect((r.amountPiasters, r.state), (30000, ReceiptState.matched));
  });

  // The service keeps the app alive all day, so a page nobody sees must not keep reading.
  testWidgets('behind other apps the pages read nothing, and read again when they show', (tester) async {
    SharedPreferences.setMockInitialValues({});
    mockPhone({'coco_link': '{"server":"$demoServer","key":"trial","store":""}'});
    await open(tester);
    final states = [AppLifecycleState.resumed, AppLifecycleState.inactive, AppLifecycleState.hidden];
    for (final s in states) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    final r = Receipt(id: 'a', sender: 'VF-Cash', amountPiasters: 10000, last4: const ['1234'], receivedAt: DateTime.now(), state: ReceiptState.sent);
    await (await SharedPreferences.getInstance()).setString('coco_transfers', jsonEncode([r.toJson()]));
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
    expect(find.text('كل التحويلات المقروءة (0)'), findsOneWidget);
    for (final s in states.reversed.skip(1)) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pumpAndSettle();
    expect(find.text('كل التحويلات المقروءة (1)'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  }, timeout: const Timeout(Duration(seconds: 60)));

  testWidgets('the report counts whole days: today, 7 days and 30', (tester) async {
    final now = DateTime.now();
    Receipt r(int daysAgo) => Receipt(
        id: '$daysAgo', sender: 'VF-Cash', amountPiasters: 10000, last4: const ['1234'], receivedAt: DateTime(now.year, now.month, now.day - daysAgo), state: ReceiptState.sent);
    SharedPreferences.setMockInitialValues({'coco_transfers': jsonEncode([for (final d in [0, 1, 6, 7, 29, 30]) r(d).toJson()])});
    mockPhone({'coco_link': '{"server":"$demoServer","key":"trial","store":"متجر"}'});
    await open(tester);
    for (final (tab, count) in [('اليوم', 1), ('7 أيام', 3), ('30 يومًا', 5)]) {
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      expect(find.text('كل التحويلات المقروءة ($count)'), findsOneWidget, reason: tab);
    }
    await tester.pumpWidget(const SizedBox());
  }, timeout: const Timeout(Duration(seconds: 60)));
}
