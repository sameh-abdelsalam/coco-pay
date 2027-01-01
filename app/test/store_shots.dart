// The app's own screens as pictures, for its Google Play page: `flutter test test/store_shots.dart`
// writes build/shots/*.png. Not a check; the name keeps it out of `flutter test`.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:coco_pay/link/session.dart';
import 'package:coco_pay/main.dart';
import 'package:coco_pay/reader/receipts.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

void main() {
  final shot = GlobalKey();

  Future<void> fonts() async {
    for (final f in jsonDecode(await rootBundle.loadString('FontManifest.json')) as List) {
      final loader = FontLoader(f['family'] as String);
      for (final a in f['fonts'] as List) {
        loader.addFont(rootBundle.load(a['asset'] as String));
      }
      await loader.load();
    }
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 20; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> save(WidgetTester t, String name) async {
    await settle(t);
    await t.runAsync(() async {
      final image = await (shot.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 3);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('build/shots/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  testWidgets('the screens of a linked phone, then of a new one', (t) async {
    await t.runAsync(fonts);
    debugDisableShadows = false;
    t.view
      ..devicePixelRatio = 3
      ..physicalSize = const Size(1080, 2340)
      ..padding = const FakeViewPadding(top: 108, bottom: 48)
      ..viewPadding = const FakeViewPadding(top: 108, bottom: 48);

    final now = DateTime.now();
    Receipt r(int i, String sender, int pounds, String last4, int hour, int minute, ReceiptState state, [String label = '']) => Receipt(
        id: 'shot-$i', sender: sender, amountPiasters: pounds * 100, last4: [last4], receivedAt: DateTime(now.year, now.month, now.day, hour, minute), state: state, label: label);
    final receipts = [
      r(1, 'VF-Cash', 1250, '4821', 20, 42, ReceiptState.matched, 'OR-1048'),
      r(2, 'InstaPay', 640, '7306', 20, 15, ReceiptState.matched, 'OR-1047'),
      r(3, 'VF-Cash', 385, '1594', 19, 58, ReceiptState.sent),
      r(4, 'InstaPay', 2100, '9072', 18, 31, ReceiptState.matched, 'OR-1045'),
      r(5, 'VF-Cash', 450, '3368', 17, 4, ReceiptState.matched, 'OR-1044'),
      r(6, 'VF-Cash', 790, '5217', 16, 22, ReceiptState.matched, 'OR-1042'),
      r(7, 'InstaPay', 320, '8840', 15, 9, ReceiptState.matched, 'OR-1041'),
    ];
    SharedPreferences.setMockInitialValues({
      'coco_senders': ['VF-Cash', 'InstaPay'],
      'coco_transfers': jsonEncode([for (final x in receipts) x.toJson()]),
    });
    final stored = {'coco_link': '{"server":"https://pay.cocoorders.com","key":"dk_shot","store":"متجر النور"}'};
    mockPhone(stored);
    final ms = now.millisecondsSinceEpoch;
    mockChannel('coco/device', (call) async => call.method == 'smsSenders'
        ? [
            {'address': 'VF-Cash', 'lastBody': 'تم استلام مبلغ 1250.00 جنيه. رقم العملية 012300004821', 'lastDate': ms, 'count': 64},
            {'address': 'InstaPay', 'lastBody': 'تم استلام تحويل بمبلغ 640.00 جنيه. رقم العملية 045600007306', 'lastDate': ms - 1, 'count': 38},
            {'address': 'الأهل', 'lastBody': 'كل سنة وأنت طيب', 'lastDate': ms - 2, 'count': 12},
            {'address': 'Delivery', 'lastBody': 'طلبك في الطريق إليك', 'lastDate': ms - 3, 'count': 5},
          ]
        : null);
    mockChannel('dev.fluttercommunity.plus/connectivity', (_) async => ['wifi']);
    mockChannel('dev.fluttercommunity.plus/connectivity_status', (_) async => null);
    var granted = 1;
    mockChannel('flutter.baseflow.com/permissions/methods', (call) async => switch (call.method) {
          'checkPermissionStatus' => granted,
          'requestPermissions' => {for (final p in call.arguments as List) p: granted},
          _ => null,
        });

    Future<void> open(Session session) async {
      await t.pumpWidget(const SizedBox());
      await t.runAsync(session.restore);
      await t.pumpWidget(RepaintBoundary(key: shot, child: CocoPayApp(key: UniqueKey(), session: session, showIntro: false)));
      await settle(t);
    }

    Session session() => Session(client: (s, k) => FakeApi({}, server: s, key: k));
    await open(session());
    await save(t, 'home');
    await t.tap(find.text('جهات الرسائل المعتمدة'));
    await save(t, 'senders');
    await t.tap(find.byTooltip('رجوع'));
    await settle(t);
    await t.tap(find.text('التحويلات').last);
    await save(t, 'transfers');

    granted = 0;
    await open(session());
    await t.tap(find.textContaining('عرض الصلاحيات الناقصة'));
    await settle(t);
    await t.tap(find.text('منح').first);
    await save(t, 'consent');

    stored.clear();
    await open(session());
    await save(t, 'link');
    await t.pumpWidget(const SizedBox());
    debugDisableShadows = true;
  });
}
