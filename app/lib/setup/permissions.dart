import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show IconData;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:permission_handler/permission_handler.dart';

import '../language.dart';

/// The permissions reading needs, with their state. Checked again whenever the app comes back to
/// the front (the merchant may have changed them in the phone's settings).
enum PermId {
  sms(Permission.sms, LucideIcons.messageSquare),
  notifications(Permission.notification, LucideIcons.bell);

  const PermId(this.permission, this.icon);
  final Permission permission;
  final IconData icon;

  String get title => this == sms ? tr('الرسائل', 'Messages (SMS)') : tr('الإشعارات', 'Notifications');
  String get why => this == sms
      ? tr('لقراءة رسائل الاستلام من الجهات التي تختارها فقط.', 'To read receipts from the senders you choose only.')
      : tr('إشعار ثابت يوضح أن القراءة تعمل، أو أن الاتصال انقطع.', 'A fixed notification that says reading is on, or that the internet is off.');
}

class PermissionsState extends ChangeNotifier {
  final Map<PermId, bool> granted = {for (final p in PermId.values) p: false};

  int get missing => granted.values.where((g) => !g).length;
  bool get allGranted => missing == 0;

  Future<void> refresh() async {
    for (final p in PermId.values) {
      try {
        granted[p] = await p.permission.isGranted;
      } on MissingPluginException {
        granted[p] = false; // not Android: nothing can be read
      }
    }
    notifyListeners();
  }

  /// Asks for one permission; one refused for good opens the phone's settings.
  Future<void> request(PermId id) async {
    final status = await id.permission.request();
    if (status.isPermanentlyDenied) await openAppSettings();
    await refresh();
  }
}
