import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../language.dart';
import '../reader/receipts.dart';
import '../theme/coco_theme.dart';
import '../widgets/list_row.dart';

/// Transfers read on this phone and where each stands (written by the background reader), to look one
/// up when a customer asks. Refreshed every few seconds while open.
class TransfersScreen extends StatefulWidget {
  const TransfersScreen({super.key, this.searching = false});

  /// The search box is open (the header's search button).
  final bool searching;

  @override
  State<TransfersScreen> createState() => _TransfersScreenState();
}

class _TransfersScreenState extends State<TransfersScreen> {
  static const _device = MethodChannel('coco/device');
  ReceiptLog? _log;
  Timer? _timer;
  String _query = '';

  @override
  void didUpdateWidget(TransfersScreen old) {
    super.didUpdateWidget(old);
    if (!widget.searching) _query = ''; // a closed box never hides transfers
  }

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _load());
    ReceiptLog.saved.addListener(_load);
  }

  @override
  void dispose() {
    _timer?.cancel();
    ReceiptLog.saved.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final log = await ReceiptLog.load();
    if (mounted) setState(() => _log = log);
  }

  Future<void> _kick() async {
    try {
      await _device.invokeMethod<void>('kick');
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final log = _log;
    final found = findReceipts(log?.receipts ?? const [], _query);
    return RefreshIndicator(
      color: CocoColors.brand,
      onRefresh: () async {
        await _kick();
        await Future<void>.delayed(const Duration(milliseconds: 600));
        await _load();
      },
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
        if (widget.searching) ...[
          TextField(
            autofocus: true,
            onChanged: (v) => setState(() => _query = v),
            decoration: InputDecoration(
              hintText: tr('المبلغ أو آخر أرقام العملية أو الطلب', 'Amount, last digits or order'),
              prefixIcon: Icon(LucideIcons.search, size: 18, color: CocoColors.muted),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (log == null)
          const SizedBox.shrink()
        else if (log.receipts.isEmpty)
          EmptyCard(
            icon: LucideIcons.arrowLeftRight,
            title: tr('لا توجد تحويلات بعد', 'No transfers yet'),
            message: tr('عند وصول رسالة استلام من الجهات المختارة يقرأ الهاتف المبلغ وآخر أرقام العملية، ويظهر التحويل هنا.', 'When a receipt arrives from a sender you chose, the phone reads its amount and last digits and shows it here.'),
          )
        else if (found.isEmpty)
          EmptyCard(icon: LucideIcons.search, title: tr('لا توجد نتائج', 'No results'), message: tr('اكتب المبلغ أو آخر 4 أرقام من رقم العملية أو رقم الطلب.', 'Type the amount, the last 4 digits of the transaction, or the order number.'))
        else ...[
          _Section(title: tr('التحويلات المقروءة', 'Transfers read'), count: found.length),
          for (final r in found) _ReceiptCard(receipt: r),
        ],
      ]),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.count});
  final String title;
  final int count;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
        child: Row(children: [
          Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w400, color: CocoColors.text)),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: CocoColors.surface2, borderRadius: BorderRadius.circular(CocoRadius.badge)),
            child: Text('$count', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w400)),
          ),
        ]),
      );
}

class _ReceiptCard extends StatelessWidget {
  const _ReceiptCard({required this.receipt});
  final Receipt receipt;

  @override
  Widget build(BuildContext context) {
    final r = receipt;
    final (label, color, icon) = switch (r.state) {
      ReceiptState.matched => (r.label.isEmpty ? tr('تم التأكيد', 'Confirmed') : tr('تم تأكيد ${r.label}', 'Confirmed ${r.label}'), CocoColors.brand, LucideIcons.circleCheck),
      ReceiptState.sent => (tr('وصل إلى المتجر', 'Sent to the store'), CocoColors.info, LucideIcons.check),
      ReceiptState.waiting => (tr('ينتظر الإرسال', 'Waiting to be sent'), CocoColors.warning, LucideIcons.wifiOff),
      ReceiptState.failed => (tr('لم يقبله الخادم', 'Refused by the server'), CocoColors.danger, LucideIcons.circleX),
      ReceiptState.unclear => (tr('غير واضحة', 'Not clear'), CocoColors.text2, LucideIcons.messageSquare),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: CocoColors.surface, borderRadius: BorderRadius.circular(CocoRadius.surface), border: Border.all(color: CocoColors.border)),
      child: Row(children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(color: color.withOpacity(0.1), borderRadius: BorderRadius.circular(CocoRadius.icon)),
          child: Icon(icon, color: color, size: 21),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(r.state == ReceiptState.unclear ? tr('رسالة استلام', 'Receipt message') : pounds(formatAmount(r.amountPiasters)), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w400)),
            if (r.last4.isNotEmpty) Text('${tr('آخر أرقام العملية', 'Last digits')} ${r.last4.join(tr(' أو ', ' or '))}', style: const TextStyle(fontSize: 13, color: CocoColors.text2)),
            Text('${r.sender}  ${_time(r.receivedAt)}', style: const TextStyle(fontSize: 12, color: CocoColors.muted)),
          ]),
        ),
        const SizedBox(width: 8),
        Container(
          constraints: const BoxConstraints(maxWidth: 110),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(color: color.withOpacity(0.1), borderRadius: BorderRadius.circular(CocoRadius.badge)),
          child: Text(label, textAlign: TextAlign.center, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w400, color: color)),
        ),
      ]),
    );
  }
}

String _time(DateTime t) {
  final l = t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  // 12 hours with AM/PM, like everywhere else in the platform.
  final hour = l.hour % 12 == 0 ? 12 : l.hour % 12;
  // The spaces do not break, so «PM» never falls on a line of its own.
  return '${two(l.day)}/${two(l.month)}\u00A0$hour:${two(l.minute)}\u00A0${l.hour < 12 ? 'AM' : 'PM'}';
}
