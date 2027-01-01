import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show IconData;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:permission_handler/permission_handler.dart';

/// The permissions reading needs, with their state. Checked again whenever the app comes back to
/// the front (the merchant may have changed them in the phone's settings).
enum PermId {
  sms(Permission.sms, LucideIcons.messageSquare, 'الرسائل', 'لقراءة رسائل الاستلام من الجهات التي تختارها فقط.'),
  notifications(Permission.notification, LucideIcons.bell, 'الإشعارات', 'إشعار ثابت يوضح أن القراءة تعمل، أو أن الاتصال انقطع.'),
  battery(Permission.ignoreBatteryOptimizations, LucideIcons.batteryCharging, 'العمل في الخلفية', 'حتى لا يوقف الهاتف التطبيق لتوفير البطارية.');

  const PermId(this.permission, this.icon, this.title, this.why);
  final Permission permission;
  final IconData icon;
  final String title;
  final String why;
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
