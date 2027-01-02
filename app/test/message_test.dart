import 'package:coco_pay/reader/message.dart';
import 'package:flutter_test/flutter_test.dart';

// The wordings here are made up after the usual shapes of wallet and bank messages. Real ones, with
// the personal parts changed, are added as they come (docs/PLAN.md, stage 0).
void main() {
  void transfer(String body, int piasters, List<String> last4) {
    final r = readMessage(body);
    expect(r.kind, MessageKind.transfer, reason: body);
    expect(r.amounts, [piasters], reason: body);
    expect(r.last4, last4, reason: body);
  }

  void kind(MessageKind k, String body) => expect(readMessage(body).kind, k, reason: body);

  test('a wallet message: the mobile and the balance are left out', () {
    transfer('تم استلام مبلغ 450.00 جنيه من 01012345678 احمد علي. رقم العملية 012345678901 رصيدك الحالي 1,250.50 جنيه', 45000, ['8901']);
    transfer('تم استلام مبلغ ١٬٢٠٠٫٥٠ جنيه من ٠١١٩٨٧٦٥٤٣٢. رقم العملية ٩٩٨٨٧٧٦٦٥٥٤٤ رصيدك الحالي ٢٬٤٥٠٫٥٠ جنيه', 120050, ['5544']);
  });

  test('the mobile the money came from is known, never the wallet of the merchant', () {
    String? from(String body) => readMessage(body).from;
    // Vodafone Cash about a transfer from InstaPay: the customer's own transaction number is another one.
    const instapay = 'تم استلام مبلغ 5.00 جنيه من 01012340657؛\nالمسجل بإسم احمد علي محمد\nعلى رقم محفظتك 01098769999 بتاريخ 23:10 27-01-01.\nرصيدك الحالي: 5.50 جنيه\nرقم العملية: 027500006122\n تقدر تتابع كل مصروفاتك من تاريخ المعاملات على أبلكيشن أنا فودافون http://vf.eg/vfcash';
    transfer(instapay, 500, ['6122']);
    expect(from(instapay), '01012340657');
    expect(from('تم استلام مبلغ 450 جنيه من رقم 00201012345678. رقم العملية 998877665544'), '01012345678');
    expect(from('تم استلام مبلغ 450 جنيه من احمد علي ٠١٠١٢٣٤٥٦٧٨. رقم العملية 998877665544'), '01012345678');
    expect(from('You have received EGP 450 from 01012345678. Ref 998877665544'), '01012345678');
    expect(from('تم استلام مبلغ 450 جنيه على رقم محفظتك 01098769999. رقم العملية 998877665544'), isNull);
    expect(from('تم استلام مبلغ 450 جنيه من احمد علي على محفظتك 01098769999. رقم العملية 998877665544'), isNull);
    expect(from('You have received EGP 450 from Ahmed to your wallet 01098769999. Ref 998877665544'), isNull);
    expect(from('تم استلام مبلغ 450 جنيه. رقم العملية 01098765432'), isNull);
  });

  test('a bank message: the account, the date and the time are left out', () {
    transfer('تم إضافة تحويل لحظي بمبلغ 300 جم لحسابك رقم 100234567890 بتاريخ 04/12/2026 الساعة 10:33. رقم مرجعي 5566778899', 30000, ['8899']);
    transfer('تم إضافة 750ج.م إلى حسابك ***1234 يوم 04-12. الرقم المرجعي للعملية هو: 5566127734. الرصيد المتاح 1900 ج.م', 75000, ['7734']);
  });

  test('English messages', () {
    transfer('You have received EGP 1,500.00 from Ahmed Ali. Ref: 445566778899. Your balance is EGP 9,000.25', 150000, ['8899']);
    transfer('Your account XX1234 was credited with EGP450 on 04/12/26 10:33. Transaction ID FT2600123456. Available balance EGP 1,450', 45000, ['3456']);
    transfer('Ahmed sent you 200 LE. Reference number 9988776655', 20000, ['6655']);
  });

  test('the order of the words does not matter', () {
    transfer('رقم العملية 998877665544: رصيدك 2450 جنيه بعد استلام مبلغ 500 جنيه من 01012345678', 50000, ['5544']);
  });

  test('an 11-digit transaction number that looks like a mobile counts when it is named', () {
    transfer('تم استلام مبلغ 80 جنيه من 01012345678. رقم العملية 01098765432', 8000, ['5432']);
  });

  test('a long number without a name is taken only when none is named', () {
    transfer('تم استلام 500 جنيه 998877665544', 50000, ['5544']);
    transfer('تم استلام 500 جنيه. 123456789012. رقم العملية 998877665544', 50000, ['5544']);
  });

  test('fees are not the amount, and an amount written twice is one', () {
    transfer('تم استلام مبلغ 500 جنيه برسوم 1 جنيه. رقم العملية 998877665544', 50000, ['5544']);
    transfer('استلام 500 جنيه: تم إضافة مبلغ 500.00 جنيه لرصيدك. رقم العملية 998877665544', 50000, ['5544']);
  });

  test('a transfer to the merchant and one from the merchant are told apart', () {
    transfer('تم تحويل مبلغ 500 جنيه إلى حسابك. رقم المرجع 998877665544', 50000, ['5544']);
    kind(MessageKind.other, 'تم تحويل مبلغ 500 جنيه إلى 01012345678. رقم العملية 998877665544');
    kind(MessageKind.other, 'تم خصم 500 جنيه من حسابك. رقم العملية 998877665544');
    kind(MessageKind.other, 'You have sent EGP 500 to 01012345678. Ref 998877665544');
  });

  test('codes, offers and balances are not transfers', () {
    kind(MessageKind.other, 'رمز التحقق الخاص بك هو 482133');
    kind(MessageKind.other, 'عرض خاص: اشحن بمبلغ 100 جنيه واحصل على 50 جنيه. كود 123456');
    kind(MessageKind.other, 'رصيدك الحالي 1,250.50 جنيه. رقم العملية 012345678901');
  });

  test('a balance, limit or statement the merchant asked for is silent', () {
    kind(MessageKind.other, 'رصيد حسابك في فودافون كاش الحالي 123.45 جنيه');
    kind(MessageKind.other, 'رصيد محفظتك 500 جنيه. الحد المتبقي للاستلام هذا الشهر 60,000 جنيه');
    kind(MessageKind.other, 'آخر 3 عمليات: استلام 500 جنيه، تحويل 200 جنيه، استلام 80 جنيه');
    kind(MessageKind.other, 'تم خصم 0.50 جنيه رسوم الاستعلام عن الرصيد');
    kind(MessageKind.other, 'Your balance is EGP 900. Remaining limit for incoming transfers EGP 5,000');
    kind(MessageKind.review, 'تم استلام مبلغ 500 جنيه. رصيدك الحالي 900 جنيه');
  });

  test('a message that failed, waits, or goes both ways never confirms by itself', () {
    kind(MessageKind.review, 'لم يتم استلام مبلغ 500 جنيه. رقم العملية 998877665544');
    kind(MessageKind.review, 'سيتم إضافة مبلغ 500 جنيه لحسابك. رقم العملية 998877665544');
    kind(MessageKind.review, 'تم استلام طلب سحب مبلغ 500 جنيه. رقم العملية 998877665544');
    kind(MessageKind.review, 'Your incoming transfer of EGP 500 is pending. Ref 998877665544');
  });

  test('two amounts, no number or an amount that is not exact go to the merchant', () {
    final two = readMessage('تم إضافة 750 جنيه، 1,900 جنيه، رقم مرجعي 5566127734');
    expect(two.kind, MessageKind.review);
    expect(two.amounts, [75000, 190000]);
    expect(two.last4, ['7734']);
    kind(MessageKind.review, 'تم استلام مبلغ 500 جنيه');
    kind(MessageKind.review, 'تم استلام مبلغ 450,50 جنيه. رقم العملية 998877665544');
    kind(MessageKind.review, 'تم استلام مبلغ -500 جنيه. رقم العملية 998877665544');
  });

  test('an unknown wording with an amount and a number is shown, not lost', () {
    kind(MessageKind.review, 'حوالة جديدة 500 جنيه. رقم العملية 998877665544');
  });

  test('wordings that once got lost', () {
    transfer('تم تحويل مبلغ 500.00 جنيه إلى حسابك. رقم المرجع 998877665544', 50000, ['5544']);
    transfer('تم تحويل 500.00 جنيه لك. رقم المرجع 998877665544', 50000, ['5544']);
    transfer('Incoming transaction: 1500 EGP received. Ref 998877665544', 150000, ['5544']);
    transfer('Received. Ref 998877665544 EGP 500', 50000, ['5544']);
    transfer('تم استلام 500 جنيه. رقم العملية 998877665544. الرصيد الحالي 1900 جنيه', 50000, ['5544']);
    transfer('Received 500EGP.Ref:998877665544', 50000, ['5544']);
    kind(MessageKind.review, 'تم استلام 500 من احمد. رقم العملية 998877665544');
  });

  test('money out with a word of receiving in it never confirms by itself', () {
    kind(MessageKind.review, 'تم تحويل 500 جنيه إلى 01012345678 وتم إضافة 5 نقاط. رقم العملية 998877665544');
    kind(MessageKind.other, 'تم تحويل 500 جنيه إلى 01012345678. رقم العملية 998877665544. شكرا لك');
    kind(MessageKind.review, 'Your payment of EGP 500 was received. Ref 998877665544');
    kind(MessageKind.review, 'تم استلام سداد فاتورة بمبلغ 500 جنيه. رقم العملية 998877665544');
  });

  test('a help line is never the transaction number', () {
    kind(MessageKind.review, 'تم استلام 500 جنيه. للاستفسار 0225551234');
    kind(MessageKind.review, 'تم استلام 500 جنيه. 998877665544 او 112233445566');
    transfer('تم استلام 500 جنيه. رقم العملية 998877665544. للاستفسار 0225551234', 50000, ['5544']);
  });

  test('only 4 digits of each number are given for sending', () {
    final r = readMessage('تم استلام مبلغ 500 جنيه. رقم العملية 998877665544، رقم مرجعي 112233445566');
    expect(r.last4, ['5544', '5566']);
    expect(r.numbers, ['998877665544', '112233445566']);
  });
}
