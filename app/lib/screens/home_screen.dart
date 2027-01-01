import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../demo.dart';
import '../language.dart';
import '../link/session.dart';
import '../setup/permissions_screen.dart';
import '../setup/senders_screen.dart';
import '../theme/coco_theme.dart';
import '../reader/receipts.dart';
import '../widgets/coco_sheet.dart';
import '../widgets/list_row.dart';

/// The home screen: whether automatic confirmation runs on this phone, and the steps to turn it on.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) {
    final setup = session.setup;
    final link = session.link;
    if (link == null) return const SizedBox(); // just unlinked, while the page fades out
    return ListenableBuilder(
      listenable: Listenable.merge([setup, session.perms]),
      builder: (context, _) => ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
        if (session.demo) ...[const _DemoCard(), const SizedBox(height: 12)],
        _StatusCard(session: session),
        const SizedBox(height: 12),
        CocoCard(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Column(children: [
            ListRow(icon: LucideIcons.store, title: tr('المتجر المرتبط', 'Linked store'), value: session.demo ? link.storeName : '${link.store}\n${link.host}', tag: tr('مربوط', 'Linked')),
            ListRow(
              icon: LucideIcons.inbox,
              title: tr('جهات الرسائل المعتمدة', 'Trusted senders'),
              subtitle: setup.senders.isEmpty ? tr('اختر المحفظة أو البنك الذي يرسل رسائل الاستلام', 'Choose the wallet or bank that sends the receipts') : null,
              value: setup.senders.isEmpty ? null : setup.senders.join('، '),
              tag: setup.senders.isEmpty ? null : tr('تم', 'Done'),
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

/// The trial: one tap shows a wallet's message, then the transfer read from it and its order.
class _DemoCard extends StatelessWidget {
  const _DemoCard();

  Future<void> _try(BuildContext context) async {
    final now = DateTime.now();
    final message = demoMessage(now);
    final read = await showCocoSheet<bool>(
      context,
      CocoSheet(tone: SheetTone.info, icon: LucideIcons.messageSquare, title: tr('رسالة مثال من المحفظة', "A wallet's sample message"), message: message, action: tr('اقرأ الرسالة', 'Read the message')),
    );
    if (read != true) return;
    final r = await readDemoMessage(message, now);
    if (!context.mounted) return;
    await showCocoSheet<void>(
      context,
      CocoSheet(
        tone: SheetTone.success,
        title: tr('تم تأكيد الطلب ${r.label}', 'Order ${r.label} confirmed'),
        message: '${tr('المبلغ', 'Amount')} ${pounds(formatAmount(r.amountPiasters))}\n${tr('آخر أرقام العملية', 'Last digits')} ${r.last4.join()}',
        action: tr('حسنًا', 'OK'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => CocoCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr('وضع التجربة', 'Trial'), style: const TextStyle(fontSize: 17)),
          const SizedBox(height: 2),
          Text(
            tr('المتجر والطلبات أمثلة، ولا يخرج شيء من هاتفك. جرّب رسالة مثال، أو اختر جهة رسائل وسيقرأ التطبيق رسائلها الجديدة.',
                'The store and its orders are samples, and nothing leaves your phone. Try a sample message, or choose a sender and the app reads its new messages.'),
            style: const TextStyle(fontSize: 13, color: CocoColors.text2, height: 1.5),
          ),
          const SizedBox(height: 14),
          FilledButton(onPressed: () => _try(context), child: Text(tr('جرّب رسالة مثال', 'Try a sample message'))),
        ]),
      );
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
              Text(ready ? tr('القراءة تعمل', 'Reading is on') : tr('القراءة لم تبدأ بعد', 'Reading has not started'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w400)),
              const SizedBox(height: 2),
              Text(ready ? tr('يقرأ الهاتف رسائل الاستلام ويؤكد الطلبات المطابقة.', 'The phone reads receipt messages and confirms the matching orders.') : tr('امنح الصلاحيات واختر جهات الرسائل لتبدأ القراءة.', 'Give the permissions and choose the senders to start.'),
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
            label: Text(tr('عرض الصلاحيات الناقصة (${perms.missing})', 'Show missing permissions (${perms.missing})')),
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

/// A short report of what this phone read today, in 7 days or in 30 (owner, 2026-12-04 and 2027-01-01): the amounts and transfers that
/// confirmed an order, out of all it read. Read from the phone's own log.
class _ReportCard extends StatefulWidget {
  const _ReportCard();

  @override
  State<_ReportCard> createState() => _ReportCardState();
}

class _ReportCardState extends State<_ReportCard> {
  ReceiptLog? _log;
  Timer? _timer;
  int _days = 1;

  @override
  void initState() {
    super.initState();
    _load();
    // Read again like the transfers page, so a match made while the page is open shows.
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _load());
    ReceiptLog.saved.addListener(_load);
  }

  @override
  void dispose() {
    _timer?.cancel();
    ReceiptLog.saved.removeListener(_load);
    super.dispose();
  }

  void _load() => ReceiptLog.load().then((l) {
        if (mounted) setState(() => _log = l);
      });

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final from = DateTime(now.year, now.month, now.day - _days + 1); // whole days, today included
    final read = (_log?.receipts ?? const <Receipt>[]).where((r) => !r.receivedAt.isBefore(from) && r.state != ReceiptState.unclear).toList();
    final confirmed = read.where((r) => r.state == ReceiptState.matched).toList();
    int sum(List<Receipt> l) => l.fold(0, (s, r) => s + r.amountPiasters);
    return CocoCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr('تقرير التحويلات', 'Transfers report'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w400)),
        const SizedBox(height: 10),
        Row(children: [
          for (final (days, label) in [(1, tr('اليوم', 'Today')), (7, tr('7 أيام', '7 days')), (30, tr('30 يومًا', '30 days'))]) ...[
            if (days > 1) const SizedBox(width: 8),
            Expanded(
              child: TextButton(
                style: TextButton.styleFrom(
                  minimumSize: const Size.fromHeight(44),
                  backgroundColor: days == _days ? CocoColors.brandLight : CocoColors.surface2,
                  foregroundColor: days == _days ? CocoColors.brandLightText : CocoColors.text2,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(CocoRadius.control)),
                ),
                onPressed: () => setState(() => _days = days),
                child: Semantics(selected: days == _days, child: Text(label)),
              ),
            ),
          ],
        ]),
        const SizedBox(height: 12),
        _ReportLine(icon: LucideIcons.circleCheck, color: CocoColors.brand, label: tr('تحويلات أكدت طلبات', 'Confirmed an order'), count: confirmed.length, amount: sum(confirmed)),
        const SizedBox(height: 10),
        _ReportLine(icon: LucideIcons.receipt, color: CocoColors.text2, label: tr('كل التحويلات المقروءة', 'All transfers read'), count: read.length, amount: sum(read)),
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
        Text(pounds(formatAmount(amount)), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w400)),
      ]);
}
