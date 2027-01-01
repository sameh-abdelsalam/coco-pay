import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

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
      const CocoSheet(
        tone: SheetTone.error,
        icon: LucideIcons.unlink,
        title: 'فك ربط هذا الهاتف؟',
        message: 'يتوقف هذا الهاتف عن تأكيد التحويلات حتى تربطه مرة أخرى، وتُحذف منه قائمة التحويلات، وما لم يُرسل منها.',
        action: 'فك الربط',
        secondary: 'إلغاء',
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
          ListRow(icon: LucideIcons.inbox, title: 'جهات الرسائل', subtitle: setup.senders.isEmpty ? 'لم تُختر بعد' : null, value: setup.senders.isEmpty ? null : setup.senders.join('، '), onTap: () => openSendersScreen(context, setup)),
          ListRow(icon: LucideIcons.shieldCheck, title: 'الصلاحيات', subtitle: session.perms.allGranted ? 'كل الصلاحيات مفعّلة' : 'صلاحيات ناقصة: ${session.perms.missing}', onTap: () => openPermissionsScreen(context, session.perms)),
          const ListRow(icon: LucideIcons.fileText, title: 'سياسة الخصوصية', onTap: openPrivacy),
        ]),
      ),
      const SizedBox(height: 12),
      CocoCard(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        child: ListRow(icon: LucideIcons.unlink, title: 'فك ربط الهاتف', danger: true, onTap: () => _unlink(context)),
      ),
    ]));
  }
}

