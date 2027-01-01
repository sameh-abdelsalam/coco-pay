import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;

import '../language.dart';
import '../theme/coco_theme.dart';
import '../widgets/app_header.dart';
import '../widgets/appear.dart';
import '../widgets/coco_route.dart';
import '../widgets/coco_sheet.dart';
import '../widgets/list_row.dart';
import 'permissions.dart';

/// The permissions page (owner, 2026-11-26): opens right after linking and from the home card's
/// button. Each permission shows its state with an icon (green check or amber alert), why it is
/// needed, and a button to grant it. States are checked again when the app returns to the front.
Future<void> openPermissionsScreen(BuildContext context, PermissionsState perms) =>
    Navigator.of(context).push(CocoRoute<void>(PermissionsScreen(perms: perms)));

/// Said before the phone asks to read messages, and nothing is read without «موافق»: closing the
/// sheet any other way is a no. Google Play asks for these words; keep them true to the reader.
Future<bool> agreeToReadMessages(BuildContext context) async =>
    await showCocoSheet<bool>(
      context,
      CocoSheet(
        tone: SheetTone.info,
        icon: LucideIcons.messageSquare,
        title: tr('قراءة رسائل الاستلام', 'Reading receipt messages'),
        message: tr('يقرأ كوكو باي رسائل SMS الواردة من المحافظ والبنوك التي تختارها، ليؤكد طلبات متجرك تلقائيًا، حتى عندما يكون التطبيق مغلقًا أو غير مستخدم.\n\n', "CoCo Pay reads the SMS messages received from the wallets and banks you choose, to confirm your store's orders automatically, even when the app is closed or not in use.\n\n") +
            tr('يرسل إلى متجرك المرتبط فقط: المبلغ، وآخر 4 أرقام من رقم العملية ومن موبايل المحوّل، واسم المرسل، ووقت الرسالة. لا يخرج نص الرسالة من هاتفك.\n\n', "It sends to your linked store only: the amount, the last 4 digits of the transaction number and of the mobile the money came from, the sender's name and the time. A message's text never leaves your phone.\n\n") +
            tr('يعرض لك أسماء المرسلين في هاتفك لتختار منهم، ولا يحفظ رسائل غير المختارين ولا يرسلها.', 'It shows the senders on your phone so you can choose. Messages from anyone else are never kept or sent.'),
        action: tr('موافق', 'I agree'),
        secondary: tr('لا أوافق', 'I do not agree'),
      ),
    ) ==
    true;

class PermissionsScreen extends StatefulWidget {
  const PermissionsScreen({super.key, required this.perms});
  final PermissionsState perms;

  @override
  State<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends State<PermissionsScreen> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.perms.refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) widget.perms.refresh();
  }

  Future<void> _grant(PermId p) async {
    if (p == PermId.sms && !await agreeToReadMessages(context)) return;
    await widget.perms.request(p);
  }

  @override
  Widget build(BuildContext context) {
    final perms = widget.perms;
    return Scaffold(
      body: Column(children: [
        ScreenBar(title: tr('الصلاحيات', 'Permissions')),
        Expanded(
          child: ListenableBuilder(
            listenable: perms,
            builder: (context, _) => Appear(
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 120), children: [
                ScreenHeading(
                  title: perms.allGranted ? tr('كل الصلاحيات مفعّلة', 'All permissions are on') : tr('صلاحيات مطلوبة', 'Permissions needed'),
                  description: perms.allGranted
                      ? tr('يستطيع التطبيق قراءة رسائل الاستلام وتأكيد التحويلات.', 'The app can read receipts and confirm transfers.')
                      : tr('امنح الصلاحيات الناقصة ليعمل التأكيد التلقائي. لا يقرأ التطبيق إلا ما يخص التحويلات.', 'Give the missing ones so confirming works by itself. The app reads only the senders you choose.'),
                ),
                for (final p in PermId.values) _PermCard(info: p, granted: perms.granted[p] ?? false, onGrant: () => _grant(p)),
                const SizedBox(height: 6),
                // Xiaomi, Oppo, Huawei... stop a closed app until auto-start is on, on the app's own page.
                Text(
                  tr('إذا أوقف الهاتف التطبيق بعد إغلاقه، افتح صفحة التطبيق في إعدادات الهاتف وفعّل «التشغيل التلقائي» إن وُجد.', "If the phone stops the app after you close it, open the app's page in the phone settings and turn on auto-start if it is there."),
                  style: TextStyle(fontSize: 13, color: CocoColors.text2, height: 1.6),
                ),
                const SizedBox(height: 4),
                Align(alignment: AlignmentDirectional.centerStart, child: TextButton(onPressed: openAppSettings, child: Text(tr('فتح صفحة التطبيق', "Open the app's page")))),
              ]),
            ),
          ),
        ),
      ]),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: FilledButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('متابعة', 'Continue'))),
      ),
    );
  }
}

class _PermCard extends StatelessWidget {
  const _PermCard({required this.info, required this.granted, required this.onGrant});
  final PermId info;
  final bool granted;
  final VoidCallback onGrant;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: CocoColors.surface,
          borderRadius: BorderRadius.circular(CocoRadius.surface),
          border: Border.all(color: CocoColors.border),
        ),
        child: Row(children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: CocoColors.surface2, borderRadius: BorderRadius.circular(CocoRadius.icon)),
            child: Icon(info.icon, size: 21, color: CocoColors.text),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(child: Text(info.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w400))),
                const SizedBox(width: 6),
                Icon(granted ? LucideIcons.circleCheck : LucideIcons.circleAlert, size: 18, color: granted ? CocoColors.brand : CocoColors.warning),
              ]),
              const SizedBox(height: 2),
              Text(info.why, style: const TextStyle(fontSize: 13, color: CocoColors.text2, height: 1.5)),
            ]),
          ),
          const SizedBox(width: 8),
          if (granted)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: CocoColors.brandLight, borderRadius: BorderRadius.circular(CocoRadius.badge)),
              child: Text(tr('مفعّلة', 'On'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w400, color: CocoColors.brandLightText)),
            )
          else
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(72, 38), padding: const EdgeInsets.symmetric(horizontal: 14)),
              onPressed: onGrant,
              child: Text(tr('منح', 'Allow')),
            ),
        ]),
      );
}
