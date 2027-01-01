import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'numbers.dart';

/// What the phone read and where each transfer stands, kept on the phone (the background reader
/// writes, the screens read).

enum ReceiptState {
  /// Read, waiting for the internet to be sent.
  waiting,

  /// Sent; it pays an order once its customer writes the number.
  sent,

  /// It paid an order.
  matched,

  /// The server will never take it as it is.
  failed,

  /// Money came in, but the amount or the number is not clear. Not sent.
  unclear,
}

/// One message is one transfer for ever: the same message read again, on another phone or after the
/// app was installed again, has the same id. The text cannot be read back from it.
String transferId(String sender, String body) => sha256.convert(utf8.encode('$sender|$body')).toString();

class Receipt {
  const Receipt({required this.id, required this.sender, required this.amountPiasters, required this.last4, this.fromLast4 = '', required this.receivedAt, required this.state, this.label = ''});
  final String id;
  final String sender;

  /// The amount in whole piasters, never a double.
  final int amountPiasters;

  /// The last 4 digits of each possible transaction number in the message.
  final List<String> last4;

  /// The last 4 digits of the mobile the money came from, empty when the message has none.
  final String fromLast4;
  final DateTime receivedAt;
  final ReceiptState state;

  /// What it paid, in the store's words (an order's number).
  final String label;

  Receipt moved(ReceiptState to, {String label = ''}) =>
      Receipt(id: id, sender: sender, amountPiasters: amountPiasters, last4: last4, fromLast4: fromLast4, receivedAt: receivedAt, state: to, label: label);

  /// After the server's answer: it has the transfer, and says what it paid.
  Receipt answered(Map m) => m['payment_id'] == null ? moved(ReceiptState.sent) : moved(ReceiptState.matched, label: '${m['label'] ?? ''}');

  Map<String, Object> toJson() => {
        'id': id,
        'sender': sender,
        'amount': amountPiasters,
        'last4': last4,
        'fromLast4': fromLast4,
        'receivedAt': receivedAt.toIso8601String(),
        'state': state.name,
        'label': label,
      };

  factory Receipt.fromJson(Map m) => Receipt(
        id: m['id'] as String,
        sender: m['sender'] as String,
        amountPiasters: m['amount'] as int,
        last4: [for (final n in m['last4'] as List) '$n'],
        fromLast4: '${m['fromLast4'] ?? ''}',
        receivedAt: DateTime.parse('${m['receivedAt']}'),
        state: ReceiptState.values.byName('${m['state']}'),
        label: '${m['label'] ?? ''}',
      );
}

/// The transfers holding [query] in the amount, the last digits, the order or the sender. An empty
/// query finds all; Arabic digits are read as English ones.
List<Receipt> findReceipts(List<Receipt> all, String query) {
  final q = latinDigits(query).trim().toLowerCase();
  return all
      .where((r) => [formatAmount(r.amountPiasters), formatAmount(r.amountPiasters).replaceAll(',', ''), ...r.last4, r.fromLast4, r.label, r.sender].any((v) => v.toLowerCase().contains(q)))
      .toList();
}

class ReceiptLog {
  static const _receiptsKey = 'coco_transfers';
  static const _seenKey = 'coco_sms_seen';
  /// shortcut: a month of 60 transfers a day; a busier store's month report would miss its oldest.
  static const _max = 2000;

  /// Rung after this side of the app wrote the log (the background reader runs apart).
  static final saved = ValueNotifier(0);

  List<Receipt> receipts = [];

  /// Up to when the phone's own SMS inbox was read; set at the first pass, so nothing older than
  /// the linking is ever read. null only before that pass.
  DateTime? seenTo;

  /// How many senders are read, for the phone's report.
  int senders = 0;

  /// Reads the log fresh from the phone (the other isolate may have written it).
  static Future<ReceiptLog> load() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final log = ReceiptLog();
    List stored;
    try {
      stored = jsonDecode(p.getString(_receiptsKey) ?? '[]') as List;
    } catch (_) {
      stored = const [];
    }
    for (final m in stored) {
      // One damaged entry is dropped; it must never stop the reader from reading every later one.
      try {
        log.receipts.add(Receipt.fromJson(m as Map));
      } catch (_) {}
    }
    final seen = p.getInt(_seenKey);
    log.seenTo = seen == null ? null : DateTime.fromMillisecondsSinceEpoch(seen);
    log.senders = p.getStringList('coco_senders')?.length ?? 0;
    return log;
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    receipts.sort((a, b) => b.receivedAt.compareTo(a.receivedAt));
    // The oldest are dropped past the limit, but never one that was not sent yet.
    if (receipts.length > _max) receipts = [...receipts.take(_max), ...receipts.skip(_max).where((r) => r.state == ReceiptState.waiting)];
    await p.setString(_receiptsKey, jsonEncode([for (final r in receipts) r.toJson()]));
    if (seenTo != null) await p.setInt(_seenKey, seenTo!.millisecondsSinceEpoch);
    saved.value++;
  }

  static Future<void> clear() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_receiptsKey);
    await p.remove(_seenKey);
  }
}

/// An amount in piasters as shown in the app: thousands separated, piasters only when there are
/// any (450, 1,250.50).
String formatAmount(int piasters) {
  final grouped = '${piasters ~/ 100}'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  final frac = piasters % 100;
  return frac == 0 ? grouped : '$grouped.${frac.toString().padLeft(2, '0')}';
}
