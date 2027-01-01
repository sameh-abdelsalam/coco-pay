import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The SMS senders the merchant trusts, kept on this phone. Nothing else is set up: every SIM is
/// read, and the app finds the amount and the number by itself.
class SetupStore extends ChangeNotifier {
  static const _sendersKey = 'coco_senders';

  List<String> senders = const [];

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    await p.reload(); // the background reader and the screens run apart
    senders = p.getStringList(_sendersKey) ?? const [];
    notifyListeners();
  }

  Future<void> chooseSenders(List<String> value) async {
    senders = List.unmodifiable(value);
    await (await SharedPreferences.getInstance()).setStringList(_sendersKey, value);
    await syncSendersToPhone();
    notifyListeners();
  }

  /// Tells the phone side which senders are chosen, so SmsReceiver queues nothing else: the phone's
  /// other messages are never kept on it.
  Future<void> syncSendersToPhone() async {
    try {
      await const MethodChannel('coco/device').invokeMethod<void>('setSenders', {'senders': senders});
    } catch (_) {
      // Not Android: the reader still filters by sender before keeping anything.
    }
  }

  Future<void> clear() => chooseSenders(const []);
}
