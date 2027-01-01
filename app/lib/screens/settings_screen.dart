import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../language.dart';
import '../link/session.dart';
import '../theme/coco_theme.dart';
import '../widgets/coco_sheet.dart';
import '../setup/permissions_screen.dart';
import '../setup/senders_screen.dart';
import '../widgets/contact_links.dart';
import '../widgets/list_row.dart';

/// Settings: the trusted senders, the permissions, and unlinking this phone.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.session});
  final Session session;

  Future<void> _unlink(BuildContext context) async {
    final yes = await showCocoSheet<bool>(
      context,
      CocoSheet(
        tone: SheetTone.error,
        icon: LucideIcons.unlink,
        title: session.demo ? tr('إنهاء التجربة؟', 'End the trial?') : tr('فك ربط هذا الهاتف؟', 'Unlink this phone?'),
        message: session.demo ? tr('تُحذف تحويلات التجربة من هذا الهاتف.', "The trial's transfers are deleted from this phone.") : tr('يتوقف هذا الهاتف عن تأكيد التحويلات حتى تربطه مرة أخرى، وتُحذف منه قائمة التحويلات، وما لم يُرسل منها.', 'This phone stops confirming transfers until you link it again. Its list of transfers is deleted, with any not sent yet.'),
        action: session.demo ? tr('إنهاء', 'End') : tr('فك الربط', 'Unlink'),
        secondary: tr('إلغاء', 'Cancel'),
      ),
    );
    if (yes == true) await session.unlink();
  }

  @override
  Widget build(BuildContext context) {
    final setup = session.setup;
    return ListenableBuilder(listenable: Listenable.merge([setup, session.perms]), builder: (context, _) => ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
      CocoCard(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Column(children: [
          ListRow(icon: LucideIcons.inbox, title: tr('جهات الرسائل', 'Senders'), subtitle: setup.senders.isEmpty ? tr('لم تُختر بعد', 'Not chosen yet') : null, value: setup.senders.isEmpty ? null : setup.senders.join('، '), onTap: () => openSendersScreen(context, setup)),
          ListRow(icon: LucideIcons.shieldCheck, title: tr('الصلاحيات', 'Permissions'), subtitle: session.perms.allGranted ? tr('كل الصلاحيات مفعّلة', 'All permissions are on') : tr('صلاحيات ناقصة: ${session.perms.missing}', 'Missing permissions: ${session.perms.missing}'), onTap: () => openPermissionsScreen(context, session.perms)),
          ListRow(icon: LucideIcons.fileText, title: tr('سياسة الخصوصية', 'Privacy policy'), onTap: openPrivacy),
        ]),
      ),
      const SizedBox(height: 12),
      CocoCard(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        child: ListRow(icon: LucideIcons.unlink, title: session.demo ? tr('إنهاء التجربة', 'End the trial') : tr('فك ربط الهاتف', 'Unlink the phone'), danger: true, onTap: () => _unlink(context)),
      ),
    ]));
  }
}

