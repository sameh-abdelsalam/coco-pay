// Reads a "money received" SMS of any wallet or bank without marked places: the merchant shows
// nothing. It finds the amount and the possible transaction numbers, and leaves out the balance,
// fees, mobiles, dates and account tails. Anything unclear goes to the merchant, never to an order.

import 'numbers.dart';

enum MessageKind {
  /// Money came in, with one amount and a transaction number.
  transfer,

  /// Maybe money in, but the amount, the number or the direction is not clear: the merchant decides.
  review,

  /// Not money in (money out, a login code, an offer, a balance).
  other,
}

class ReadMessage {
  const ReadMessage(this.kind, {this.amounts = const [], this.numbers = const [], this.from});
  final MessageKind kind;

  /// In whole piasters; exactly one when [kind] is transfer.
  final List<int> amounts;

  /// The possible transaction numbers, whole. Only their last 4 digits leave the phone.
  final List<String> numbers;

  /// The mobile the money came from, when the message names exactly one.
  final String? from;

  List<String> get last4 => {for (final n in numbers) last4Of(n)}.toList();
}

/// The last 4 digits of a transaction number, as the customer writes them.
String last4Of(String number) {
  final d = number.replaceAll(RegExp(r'\D'), '');
  return d.substring(d.length - 4);
}

/// One wording for the many ways a letter is typed, without marks, links or hidden characters.
String _plain(String text) => latinDigits(text)
    .toLowerCase()
    .replaceAll(RegExp('[\u200b-\u200f\u202a-\u202e\u2066-\u2069\u0640\u064b-\u065f]'), '')
    .replaceAll(RegExp(r'(https?://|www\.)\S+|\b[a-z][\w-]*\.[a-z]{2,}/\S*'), ' ')
    // "500EGP.Ref:99" is three words, whatever spaces were left out.
    .replaceAllMapped(RegExp(r'(\d(?:egp|le)?)[.,:;/\-](?=[a-z])'), (m) => '${m[1]} . ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceAll(RegExp('[أإآ]'), 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll('ة', 'ه')
    .trim();

/// "تم تحويل ... إلى حسابك" is money in; any other "تم تحويل" is money out.
final _toMerchant = RegExp(r'تحويل(?:[^.]|\.\d){0,60}?((الي|علي|ل) ?(حسابك|محفظتك|رصيدك)|(جنيه|ج\.? ?م|egp) (اليك|لك|لكم)(?![ء-ي]))|transferred to your');
final _transferred = RegExp(r'تم (ال)?تحويل|\btransferred to\b');
final _in = RegExp(
    r'استلام|استلمت|استقبال|استقبلت|اضافه|اضيف|ايداع|وصلك|وصل اليك|حول لك|حولك|وارد'
    r'|\b(received|credited|deposited|deposit|incoming)\b|\bsent you\b');
/// Said of money that did arrive, so a balance after it does not make it an enquiry.
final _moneyIn = RegExp(r'تم (استلام|اضافه|ايداع)|استلمت|وصلك|\b(you have received|you received|was credited)\b');
final _out = RegExp(
    r'تم خصم|تم سحب|تم دفع|تم ارسال|تم سداد|تم شراء|عمليه (شراء|سحب|دفع)|طلب سحب|قمت ب|من (حسابك|محفظتك|رصيدك)'
    r'|\b(debited|deducted|withdrawn|withdrawal|purchase)\b|\byou (have )?(sent|paid)\b|from your (account|wallet)');

/// Words that make even a "received" message uncertain: it failed, has not happened, or is an offer or a code.
final _doubt = RegExp(
    r'فشل|لم يتم|لم تتم|مرفوض|تم رفض|تعذر|معلق|قيد|سيتم|سوف|طلب (تحويل|استلام)|استرداد|استرجاع|الغاء|فاتوره|سداد|مدفوعات'
    r'|عرض|هديه|اربح|كاش باك|(رمز|كود) ?(ال)?(تحقق|تفعيل|سري)'
    r'|\b(bill|invoice|your payment|failed|declined|rejected|pending|reversed|refund|cancelled|canceled|request|requested|will be|offer|cashback|win|otp|verification|not received)\b');

/// A balance, limit or statement the merchant asked for. It may speak of receiving, but names no transaction.
final _enquiry = RegExp(r'استعلام|رصيد|كشف حساب|اخر (\d+ )?(ال)?(عمليات|معاملات|حركات)|الحد ال|المتبقي|\b(balance|statement|limit|remaining|last transactions)\b');

/// A run holding a digit: "1,250.50", "egp450", "ft2600123", "04/12/2026", "***1234".
final _run = RegExp(r'[a-z0-9*]*\d[a-z0-9*,./:\-]*');
final _dateOrTime = RegExp(r'^\d{1,4}[/\-.]\d{1,2}[/\-.]\d{1,4}|^\d{1,2}[/\-]\d{1,2}$|\d:\d');
final _plainNumber = RegExp(r'^[\d,.]+$');
final _masked = RegExp(r'\*|x{2,}\d');

final _currencyAfter = RegExp(r'^ ?(جنيها?|ج\.? ?م(?![ء-ي])|ج(?![ء-ي])|egp|l\.?e\b|pounds?)');
final _currencyBefore = RegExp(r'(egp|\bl\.?e\.?|جنيه|ج\.? ?م)[ :.]*$');
final _amountBefore = RegExp(r'(مبلغ|قيمه|amount)[^\d.]{0,12}$');
final _numberBefore = RegExp(
    r'(رقم (ال)?(عمليه|معامله|تحويل|حركه|مرجع|مرجعي)|مرجعي|المرجع|كود العمليه|\b(reference|ref|transaction|txn|trx|trn))'
    r'( ?(للعمليه|للمعامله|للتحويل|هو|هي|is|no|number|id|رقم))*[ :#.\-]*$');
final _accountBefore = RegExp(r'(حساب|بطاق|كارت|محفظ|المنتهي|ينتهي|\b(card|account|a/c|acct|wallet|ending))[^\d.]{0,16}$');
final _balance = RegExp(r'الرصيد|(?<!(الي|في|علي) )(?<!ل)رصيد|المتاح|(?<!to your )\b(balance|bal|available)\b');
final _fee = RegExp(r'رسوم|عموله|مصاريف|\b(fees?|charges?|commission)\b');
/// "from 010...", with at most a name between; "your wallet 010..." is the merchant's own.
final _fromBefore = RegExp(r'(^| )(من|المرسل|from|sender)(?![ء-ي\w])[^\d.]{0,40}$');
final _ownBefore = RegExp(r'(محفظت|حساب|رقم)ك|(^| )(الي|علي رقم) |\b(your|to)\b');
final _helpLine = RegExp(r'(استفسار|اتصل|خدمه العملاء|الخط الساخن|شكوي|\b(call|contact|hotline|support))[^\d.]{0,20}$');
final _landline = RegExp(r'^(0[23]\d{8}|0[4-9]\d{8}|0?[89]00\d{6,7})$');
final _amountWord = RegExp(r'مبلغ|قيمه|استلام|اضافه|ايداع|\b(amount|received|credited)\b');

int _lastOf(RegExp r, String s) => r.allMatches(s).lastOrNull?.start ?? -1;

ReadMessage readMessage(String body) {
  final t = _plain(body);
  final amounts = <int>{};
  final labelled = <String>{};
  final bare = <String>{};
  final senders = <String>{};
  var unreadable = false;
  var from = 0; // where the words belonging to the next number start

  for (final m in _run.allMatches(t)) {
    final run = m[0]!.replaceFirst(RegExp(r'[,./:\-]+$'), '');
    final end = m.start + run.length;
    if (_masked.hasMatch(run)) continue;
    final before = t.substring(from, m.start);
    final after = _currencyAfter.firstMatch(t.substring(end));
    // "transaction: 1500 EGP" is an amount; in "ref 12345 EGP 500" the currency belongs to the 500.
    final priced = after != null && _plainNumber.hasMatch(run) && !RegExp(r'^ ?\d').hasMatch(t.substring(end + after.end));
    final isNumber = !priced && _numberBefore.hasMatch(before) && run.replaceAll(RegExp(r'\D'), '').length >= 4;
    if (isNumber && !_dateOrTime.hasMatch(run)) {
      labelled.add(run);
      from = end;
      continue;
    }
    if (_dateOrTime.hasMatch(run)) continue;

    final bareRun = run.replaceFirst(RegExp(r'^(egp|le)|(egp|le)$'), '');
    final money = after != null || bareRun != run || _currencyBefore.hasMatch(before) || _amountBefore.hasMatch(before);
    // The nearest word says what the number is: "مبلغ 500 ... رصيدك 1,450".
    final balance = _lastOf(_balance, before), fee = _lastOf(_fee, before), amount = _lastOf(_amountWord, before);
    final notPaid = (balance > fee ? balance : fee) > amount;
    if (money) {
      if (!notPaid) {
        final p = m.start > 0 && t[m.start - 1] == '-' ? null : (_plainNumber.hasMatch(bareRun) ? piastersOf(bareRun) : null);
        p == null ? unreadable = true : amounts.add(p);
      }
      from = end + (after?.end ?? 0);
      continue;
    }
    final mobile = phoneOf(run.replaceFirst(RegExp('^00'), ''));
    if (mobile != null && _fromBefore.hasMatch(before) && !_ownBefore.hasMatch(before.substring(_lastOf(_fromBefore, before))) && !_helpLine.hasMatch(before)) senders.add(mobile);
    if (notPaid || mobile != null || _accountBefore.hasMatch(before)) continue;
    // A help line is the same in every message, so its last digits would prove nothing.
    if (_landline.hasMatch(run) || _helpLine.hasMatch(before)) continue;
    if (run.replaceAll(RegExp(r'\D'), '').length >= 6) {
      bare.add(run);
      from = end;
    }
  }

  // A number named as the transaction number wins over any other long number in the message.
  final numbers = (labelled.isNotEmpty ? labelled : bare).toList();
  ReadMessage result(MessageKind k) => ReadMessage(k, amounts: k == MessageKind.other ? const [] : amounts.toList(), numbers: k == MessageKind.other ? const [] : numbers, from: k == MessageKind.transfer && senders.length == 1 ? senders.single : null);

  final toMerchant = _toMerchant.hasMatch(t);
  final incoming = toMerchant || _in.hasMatch(t);
  final outgoing = _out.hasMatch(t) || (!toMerchant && _transferred.hasMatch(t));
  final doubt = _doubt.hasMatch(t);
  if (numbers.isEmpty && _enquiry.hasMatch(t) && !_moneyIn.hasMatch(t)) return result(MessageKind.other);
  // Money in whose amount was not found is still shown to the merchant, never lost.
  if (amounts.isEmpty && !unreadable) return result(incoming && !outgoing && numbers.isNotEmpty ? MessageKind.review : MessageKind.other);
  if (!incoming) return result(outgoing || doubt || numbers.isEmpty ? MessageKind.other : MessageKind.review);
  final clear = !outgoing && !doubt && !unreadable && amounts.length == 1 && numbers.isNotEmpty && numbers.length <= (labelled.isEmpty ? 1 : 2);
  return result(clear ? MessageKind.transfer : MessageKind.review);
}
