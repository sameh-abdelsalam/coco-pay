import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:permission_handler/permission_handler.dart';

import '../demo.dart';
import '../language.dart';
import '../api/api_client.dart';
import '../link/session.dart';
import '../setup/setup_store.dart';
import 'message.dart';
import 'receipts.dart';

/// The background reader (owner, 2026-11-26): runs inside the always-on service (CocoService.kt)
/// even when the app is closed. New SMS of the chosen senders wait in a queue on the phone; the
/// reader takes the amount and the last 4 digits of each transfer's number and sender's mobile and sends them to the server,
/// which matches them with the waiting payment. Without internet a transfer waits on the phone. The
/// message itself never leaves it, and nothing here asks the merchant for anything.

const _bg = MethodChannel('coco/bg');

/// Started by backgroundMain in main.dart (Android looks for the entry point there).
void runBackgroundReader() {
  WidgetsFlutterBinding.ensureInitialized();
  final reader = Reader();
  _bg.setMethodCallHandler((call) async {
    if (call.method == 'drain') await reader.run();
  });
  reader.run();
  // Every message, a change of the setup, and the internet coming back wake the reader at once; this is only the check-in
  // that tells the server the phone still reads (owner, 2026-12-04: 15 minutes keeps battery low).
  Timer.periodic(const Duration(minutes: 15), (_) => reader.run());
}

class Reader {
  Reader({Future<ApiClient?> Function()? client, this.retryAfter = const Duration(seconds: 30)}) : _client = client ?? _linked;
  final Future<ApiClient?> Function() _client;

  /// A customer's payment page lasts 10 minutes, so what the server did not take is sent again soon,
  /// not at the next 15 minute check-in: after 30 seconds, then twice as long each time up to 4 minutes
  /// (a long cut costs the battery little, and the internet coming back wakes the reader at once).
  final Duration retryAfter;
  Timer? _retry;
  int _tries = 0;
  bool _busy = false;
  bool _again = false;

  static Future<ApiClient?> _linked() async {
    final link = await Link.saved();
    return link == null ? null : clientFor(link.server, link.key);
  }

  /// One pass: take the queue, read it, send what waits. Calls during a pass run once after it.
  Future<void> run() async {
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      do {
        _again = false;
        await _pass();
      } while (_again);
    } catch (_) {
      // A failed pass is tried again on the next wake; the queue is kept.
    } finally {
      _busy = false;
    }
  }

  Future<void> _pass() async {
    final setup = SetupStore();
    await setup.load();
    final log = await ReceiptLog.load();
    final inbox = await _bg.invokeListMethod<Map>('readInbox') ?? const [];

    // What arrived while the phone had stopped the app is still in the phone's own SMS inbox.
    final passAt = DateTime.now();
    final missed = log.seenTo == null
        ? const <Map>[]
        : await _bg.invokeListMethod<Map>('smsSince', {'senders': setup.senders, 'since': log.seenTo!.millisecondsSinceEpoch});
    for (final m in [...inbox, ...?missed]) {
      final sender = '${m['address'] ?? ''}';
      if (!setup.senders.contains(sender)) continue; // not a chosen sender: never kept or sent
      take(log, sender, '${m['body'] ?? ''}', DateTime.fromMillisecondsSinceEpoch((m['date'] as num?)?.toInt() ?? passAt.millisecondsSinceEpoch));
    }
    // Two minutes again next time: a message being saved right now is not skipped. Without the
    // permission nothing was read, so the start stays where it is. A full page goes on from its end.
    if (missed != null) {
      log.seenTo = missed.length < 200 ? passAt.subtract(const Duration(minutes: 2)) : DateTime.fromMillisecondsSinceEpoch((missed.last['seen'] as num).toInt());
    }
    // Saved, then dropped from the queue, then sent: a pass cut short anywhere loses nothing, and a
    // message read twice counts once.
    await log.save();
    if (inbox.isNotEmpty) await _bg.invokeMethod<void>('dropInbox', {'ids': [for (final m in inbox) '${m['id']}']});

    final stopped = await send(log);
    await log.save();
    _retry?.cancel();
    // A transfer is tried until it is taken. The phone's report alone is tried 3 times, then waits for
    // the next wake: nobody is paying, and the battery is not spent on it.
    if (stopped != null && stopped.code != 'unauthorized' && (_tries < 3 || log.receipts.any((r) => r.state == ReceiptState.waiting))) {
      _retry = Timer(retryAfter * (1 << _tries), run);
      if (_tries < 3) _tries++;
    } else {
      _tries = 0;
    }
    await _status(log, stopped);
  }

  /// Reads one message into the log. A balance, a code, an offer or money out is dropped in silence;
  /// a message whose amount or number is not clear is only kept to be seen, and confirms nothing.
  void take(ReceiptLog log, String sender, String body, DateTime at) {
    final read = readMessage(body);
    if (read.kind == MessageKind.other) return;
    final id = transferId(sender, body);
    if (log.receipts.any((r) => r.id == id)) return;
    final clear = read.kind == MessageKind.transfer;
    log.receipts.add(Receipt(
      id: id,
      sender: sender,
      amountPiasters: clear ? read.amounts.single : 0,
      last4: clear ? read.last4 : const [],
      fromLast4: read.from == null ? '' : last4Of(read.from!),
      receivedAt: at,
      state: clear ? ReceiptState.waiting : ReceiptState.unclear,
    ));
  }

  /// Sends every waiting transfer, asks what became of the sent ones, and reports how the phone is
  /// doing. Anything but a transfer the server will never take keeps it waiting. Returns why the
  /// server could not be used, or null.
  Future<ApiError?> send(ReceiptLog log) async {
    final api = await _client();
    if (api == null) return null;
    ApiError? stopped;
    for (var i = 0; i < log.receipts.length && stopped == null; i++) {
      final r = log.receipts[i];
      if (r.state != ReceiptState.waiting) continue;
      try {
        log.receipts[i] = r.answered(await api.post('/v1/device/transfers', {
          'id': r.id,
          'amount': r.amountPiasters,
          'last4': r.last4,
          if (r.fromLast4.isNotEmpty) 'from_last4': r.fromLast4,
          'sender': r.sender,
          'received_at': r.receivedAt.toUtc().toIso8601String(),
        }));
      } on ApiError catch (e) {
        if (e.code == 'invalid') {
          log.receipts[i] = r.moved(ReceiptState.failed);
        } else {
          stopped = e; // everything left waits for the next pass
        }
      }
    }
    if (stopped != null) return stopped;
    try {
      // A transfer may be matched later, when the customer writes the number.
      if (log.receipts.any((r) => r.state == ReceiptState.sent)) {
        final known = {
          for (final m in (await api.get('/v1/device/transfers'))['data'] as List) '${(m as Map)['id']}': m,
        };
        log.receipts = [for (final r in log.receipts) r.state == ReceiptState.sent && known[r.id] != null ? r.answered(known[r.id]!) : r];
      }
      await api.put('/v1/device/health', {
        'app_version': appVersion,
        ...await _smsAllowed(),
        'senders': log.senders,
        'waiting': log.receipts.where((r) => r.state == ReceiptState.waiting).length,
        'unclear': log.receipts.where((r) => r.state == ReceiptState.unclear).length,
      });
    } on ApiError catch (e) {
      return e;
    }
    return null;
  }

  Future<Map<String, bool>> _smsAllowed() async {
    try {
      return {'sms': await Permission.sms.isGranted};
    } catch (_) {
      return const {}; // cannot be read from here
    }
  }

  /// The permanent notification's line: the last transfer, or why reading does not reach the store.
  Future<void> _status(ReceiptLog log, ApiError? stopped) async {
    final last = log.receipts.where((r) => r.state != ReceiptState.unclear).firstOrNull;
    final waiting = log.receipts.where((r) => r.state == ReceiptState.waiting).length;
    final line = switch (stopped?.code) {
      'unauthorized' => stopped!.message,
      _ when waiting > 0 => tr('تحويلات تنتظر الإرسال: $waiting', 'Transfers waiting to be sent: $waiting'),
      _ when last != null => tr('آخر تحويل: ', 'Last transfer: ') + pounds(formatAmount(last.amountPiasters)) + (last.state == ReceiptState.matched ? tr('، تم التأكيد', ', confirmed') : ''),
      _ => '',
    };
    try {
      await _bg.invokeMethod<void>('status', {'line': line});
    } on MissingPluginException {
      // not inside the service
    }
  }
}
