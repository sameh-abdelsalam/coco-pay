import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:permission_handler/permission_handler.dart';

import '../theme/coco_theme.dart';
import '../widgets/app_header.dart';
import '../widgets/appear.dart';
import '../widgets/dots_spinner.dart';
import '../widgets/coco_route.dart';
import '../widgets/coco_sheet.dart';
import '../widgets/list_row.dart';
import 'device.dart';
import 'setup_store.dart';

/// Choosing who sends the wallet receipts (owner, 2026-11-26): the senders in the phone's SMS inbox,
/// likely wallets and banks first, each with its last message so the merchant recognises it. Only
/// the chosen senders are read later; other messages are never read or sent.
Future<void> openSendersScreen(BuildContext context, SetupStore setup) async {
  final status = await Permission.sms.request();
  if (!context.mounted) return;
  if (!status.isGranted) {
    final open = await showCocoSheet<bool>(
      context,
      const CocoSheet(
        tone: SheetTone.error,
        icon: LucideIcons.shieldAlert,
        title: 'إذن الرسائل مطلوب',
        message: 'يحتاج التطبيق هذا الإذن ليعرض جهات الرسائل، ثم يقرأ رسائل الجهات التي تختارها فقط.',
        action: 'فتح الإعدادات',
        secondary: 'إلغاء',
      ),
    );
    if (open == true) await openAppSettings();
    return;
  }
  await Navigator.of(context).push(CocoRoute<void>(SendersScreen(setup: setup)));
}

class SendersScreen extends StatefulWidget {
  const SendersScreen({super.key, required this.setup});
  final SetupStore setup;

  @override
  State<SendersScreen> createState() => _SendersScreenState();
}

class _SendersScreenState extends State<SendersScreen> {
  late final Set<String> _chosen = {...widget.setup.senders};
  List<SmsSender>? _senders;
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    if (_loadFailed) setState(() => _loadFailed = false);
    smsSenders().then((s) {
      if (mounted) setState(() => _senders = s);
    }).catchError((_) {
      // A failed phone read says so with a retry, never an endless spinner.
      if (mounted) setState(() { _senders = const []; _loadFailed = true; });
    });
  }

  Future<void> _save() async {
    final nav = Navigator.of(context);
    await widget.setup.chooseSenders(_chosen.toList());
    if (!mounted) return;
    showCocoSheet<void>(context, const CocoSheet(tone: SheetTone.success, title: 'تم حفظ جهات الرسائل', message: 'تُقرأ رسائل هذه الجهات فقط.'), dismissible: false);
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    if (nav.canPop()) nav.pop();
    if (nav.canPop()) nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final senders = _senders;
    return Scaffold(
      body: Column(children: [
        const ScreenBar(title: 'اختيار جهة الرسائل'),
        Expanded(
          child: senders == null
              ? const Center(child: DotsSpinner(size: 34, color: CocoColors.brand))
              : Appear(
                  child: ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 120), children: [
                    const ScreenHeading(title: 'من يرسل رسائل الاستلام؟', description: 'اختر جهة المحفظة أو البنك (مثل فودافون كاش أو انستا باي). يمكن اختيار أكثر من جهة.'),
                    if (_loadFailed) ...[
                      const EmptyCard(icon: LucideIcons.triangleAlert, title: 'تعذّرت قراءة جهات الرسائل', message: 'تأكد من السماح للتطبيق بقراءة الرسائل ثم حاول مرة أخرى.'),
                      const SizedBox(height: 10),
                      OutlinedButton(onPressed: _load, child: const Text('حاول مرة أخرى')),
                    ] else if (senders.isEmpty)
                      const EmptyCard(icon: LucideIcons.inbox, title: 'لا توجد رسائل', message: 'لم يُعثر على رسائل في صندوق الوارد بهذا الهاتف.')
                    else
                      for (final s in senders) _SenderTile(sender: s, chosen: _chosen.contains(s.address), onTap: () => setState(() => _chosen.contains(s.address) ? _chosen.remove(s.address) : _chosen.add(s.address))),
                  ]),
                ),
        ),
      ]),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: FilledButton(
          onPressed: _chosen.isEmpty ? null : _save,
          child: Text(_chosen.isEmpty ? 'اختر جهة واحدة على الأقل' : 'حفظ (${_chosen.length})'),
        ),
      ),
    );
  }
}

/// One sender: its name (user data), a "wallet" tag when it looks like one, its last message and
/// how many messages it sent.
class _SenderTile extends StatelessWidget {
  const _SenderTile({required this.sender, required this.chosen, required this.onTap});
  final SmsSender sender;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: chosen ? CocoColors.brandLight : CocoColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(CocoRadius.surface),
            side: BorderSide(color: chosen ? CocoColors.brand : CocoColors.border, width: chosen ? 1.5 : 1),
          ),
          child: InkWell(
            onTap: onTap,
            customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(CocoRadius.surface)),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(chosen ? LucideIcons.squareCheck : LucideIcons.square, size: 22, color: chosen ? CocoColors.brand : CocoColors.muted),
                  const SizedBox(width: 10),
                  Expanded(child: Text(sender.address, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w400))),
                  if (sender.likelyWallet)
                    Container(
                      margin: const EdgeInsetsDirectional.only(start: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: CocoColors.brand, borderRadius: BorderRadius.circular(CocoRadius.badge)),
                      child: const Text('محفظة غالبًا', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w400, color: CocoColors.onBrand)),
                    ),
                ]),
                const SizedBox(height: 8),
                Text(sender.lastBody, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: CocoColors.text2, height: 1.5)),
                const SizedBox(height: 6),
                Text('عدد الرسائل: ${sender.count}', style: const TextStyle(fontSize: 12, color: CocoColors.muted)),
              ]),
            ),
          ),
        ),
      );
}

