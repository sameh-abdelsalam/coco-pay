import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../link/session.dart';
import '../setup/permissions_screen.dart';
import '../setup/senders_screen.dart';
import '../theme/coco_theme.dart';
import '../reader/receipts.dart';
import '../widgets/list_row.dart';

/// The home screen: whether automatic confirmation runs on this phone, and the steps to turn it on.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) {
    final setup = session.setup;
    final link = session.link!;
    return ListenableBuilder(
      listenable: Listenable.merge([setup, session.perms]),
      builder: (context, _) => ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
        _StatusCard(session: session),
        const SizedBox(height: 12),
        CocoCard(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Column(children: [
            ListRow(icon: LucideIcons.store, title: 'المتجر المرتبط', value: '${link.store}\n${link.host}', tag: 'مربوط'),
            ListRow(
              icon: LucideIcons.inbox,
              title: 'جهات الرسائل المعتمدة',
              subtitle: setup.senders.isEmpty ? 'اختر المحفظة أو البنك الذي يرسل رسائل الاستلام' : null,
              value: setup.senders.isEmpty ? null : setup.senders.join('، '),
              tag: setup.senders.isEmpty ? null : 'تم',
              onTap: () => openSendersScreen(context, setup),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        const _ReportCard(),
      ]),
    );
  }
}

/// Whether automatic confirmation runs, organized (owner, 2026-11-26): a state icon, the title and
/// one line, a bar of the steps done, and while permissions are missing a button that opens the
/// permissions page with their count.
class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) {
    final perms = session.perms;
    final steps = [true, perms.allGranted, session.setup.senders.isNotEmpty];
    final done = steps.where((s) => s).length;
    final ready = done == steps.length;
    const amber = CocoColors.warning;
    return CocoCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(color: ready ? CocoColors.brandLight : CocoColors.warningLight, borderRadius: BorderRadius.circular(CocoRadius.container)),
            child: Icon(ready ? LucideIcons.shieldCheck : LucideIcons.shieldAlert, color: ready ? CocoColors.brand : amber, size: 26),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(ready ? 'القراءة تعمل' : 'القراءة لم تبدأ بعد', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w400)),
              const SizedBox(height: 2),
              Text(ready ? 'يقرأ الهاتف رسائل الاستلام ويؤكد الطلبات المطابقة.' : 'امنح الصلاحيات واختر جهات الرسائل لتبدأ القراءة.',
                  style: const TextStyle(fontSize: 13, color: CocoColors.text2, height: 1.5)),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(CocoRadius.badge),
              child: LinearProgressIndicator(value: done / steps.length, minHeight: 8, backgroundColor: CocoColors.surface2, color: CocoColors.brand),
            ),
          ),
          const SizedBox(width: 10),
          Text('$done / ${steps.length}', textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w400, color: CocoColors.text2)),
        ]),
        if (!perms.allGranted) ...[
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: () => openPermissionsScreen(context, perms),
            icon: const Icon(LucideIcons.shieldAlert, size: 18, color: amber),
            label: Text('عرض الصلاحيات الناقصة (${perms.missing})'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              foregroundColor: CocoColors.text,
              side: const BorderSide(color: CocoColors.warningBorder),
              backgroundColor: CocoColors.warningLight,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(CocoRadius.control)),
              textStyle: const TextStyle(fontFamily: cocoFont, fontFamilyFallback: cocoFontFallback, fontSize: 15, fontWeight: FontWeight.w400),
            ),
          ),
        ],
      ]),
    );
  }
}

/// A short report of what this phone read today (owner, 2026-12-04): the amounts and transfers that
/// confirmed an order, out of all it read. Read from the phone's own log.
class _ReportCard extends StatefulWidget {
  const _ReportCard();

  @override
  State<_ReportCard> createState() => _ReportCardState();
}

class _ReportCardState extends State<_ReportCard> {
  ReceiptLog? _log;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    // Read again like the transfers page, so a match made while the page is open shows.
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _load() => ReceiptLog.load().then((l) {
        if (mounted) setState(() => _log = l);
      });

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = (_log?.receipts ?? const <Receipt>[]).where((r) => r.receivedAt.year == now.year && r.receivedAt.month == now.month && r.receivedAt.day == now.day && r.state != ReceiptState.unclear).toList();
    final confirmed = today.where((r) => r.state == ReceiptState.matched).toList();
    int sum(List<Receipt> l) => l.fold(0, (s, r) => s + r.amountPiasters);
    return CocoCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('تقرير اليوم', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w400)),
        const SizedBox(height: 12),
        _ReportLine(icon: LucideIcons.circleCheck, color: CocoColors.brand, label: 'تحويلات أكدت طلبات', count: confirmed.length, amount: sum(confirmed)),
        const SizedBox(height: 10),
        _ReportLine(icon: LucideIcons.receipt, color: CocoColors.text2, label: 'كل التحويلات المقروءة', count: today.length, amount: sum(today)),
      ]),
    );
  }
}

class _ReportLine extends StatelessWidget {
  const _ReportLine({required this.icon, required this.color, required this.label, required this.count, required this.amount});
  final IconData icon;
  final Color color;
  final String label;
  final int count;
  final int amount;

  @override
  Widget build(BuildContext context) => Row(children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(child: Text('$label ($count)', style: const TextStyle(fontSize: 14, color: CocoColors.text))),
        Text('${formatAmount(amount)} ج.م', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w400)),
      ]);
}
