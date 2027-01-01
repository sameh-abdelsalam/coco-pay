import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:coco_pay/widgets/floating_nav.dart';
import 'package:coco_pay/widgets/coco_sheet.dart';

void main() {
  testWidgets('the sheet shows its title, message and button', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: CocoSheet(tone: SheetTone.success, title: 'تم تسجيل الدخول', message: 'مرحبًا', action: 'متابعة')),
    ));
    expect(find.text('تم تسجيل الدخول'), findsOneWidget);
    expect(find.text('متابعة'), findsOneWidget);
  });

  // A slow phone draws the closing slide late; the sheet used to stay over the app for ever.
  testWidgets('a closed sheet leaves even when the phone stops drawing for a while', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final context = tester.element(find.byType(Scaffold));
    showCocoSheet<void>(context, const CocoSheet(tone: SheetTone.progress, title: 'جارٍ ربط الهاتف'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('جارٍ ربط الهاتف'), findsOneWidget);
    Navigator.of(context).pop();
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.text('جارٍ ربط الهاتف'), findsNothing);
  });

  testWidgets('the floating bar reports the tapped tab', (tester) async {
    var tapped = -1;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        bottomNavigationBar: FloatingNav(
          items: const [NavItem(Icons.home, 'الرئيسية'), NavItem(Icons.settings, 'الإعدادات')],
          index: 0,
          onTap: (i) => tapped = i,
        ),
      ),
    ));
    await tester.tap(find.text('الإعدادات'));
    expect(tapped, 1);
  });
}

