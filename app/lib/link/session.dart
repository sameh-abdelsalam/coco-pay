import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../demo.dart';
import '../language.dart';
import '../api/api_client.dart';
import '../reader/receipts.dart';
import '../setup/permissions.dart';
import '../setup/setup_store.dart';

const _storage = FlutterSecureStorage();
const _linkKey = 'coco_link';

/// The code of one linking, from the QR or from the button on a page opened on this phone:
/// https://pay.example.com/pair#CODE or cocopay://pair?server=https://pay.example.com&code=CODE.
class PairCode {
  const PairCode(this.server, this.code);
  final String server;
  final String code;

  static PairCode? parse(String text) {
    final uri = Uri.tryParse(text.trim());
    if (uri == null) return null;
    final String server, code;
    if (uri.scheme == 'cocopay' && uri.host == 'pair') {
      server = uri.queryParameters['server'] ?? '';
      code = uri.queryParameters['code'] ?? '';
    } else if (uri.host.isNotEmpty && uri.path.endsWith('/pair')) {
      server = '${uri.scheme}://${uri.authority}${uri.path.substring(0, uri.path.length - 5)}';
      code = uri.fragment;
    } else {
      return null;
    }
    return serverAllowed(server) && RegExp(r'^[A-Za-z0-9]{10}$').hasMatch(code) ? PairCode(server, code) : null;
  }
}

/// The store this phone is linked to. The key belongs to this phone alone; the store can stop it.
class Link {
  const Link({required this.server, required this.key, required this.store});
  final String server;
  final String key;
  final String store;

  String get host => Uri.parse(server).host;

  /// The trial's store is named in the language the phone has now, not the one it started in.
  String get storeName => server == demoServer ? tr('متجر تجريبي', 'Sample store') : store;

  Map<String, String> toJson() => {'server': server, 'key': key, 'store': store};
  factory Link.fromJson(Map m) => Link(server: '${m['server']}', key: '${m['key']}', store: '${m['store']}');

  /// The saved link, also read by the background reader. A damaged one reads as none.
  static Future<Link?> saved() async {
    final raw = await _storage.read(key: _linkKey);
    if (raw == null) return null;
    try {
      final link = Link.fromJson(jsonDecode(raw) as Map);
      return serverAllowed(link.server) ? link : null;
    } catch (_) {
      return null;
    }
  }
}

/// The phone's link to a store, kept in the phone's secure storage. While it is linked, the
/// always-on service (CocoService.kt) runs with its permanent notification.
class Session extends ChangeNotifier {
  Session({ApiClient Function(String server, String? key)? client}) : _client = client ?? clientFor {
    setup.addListener(_report);
    perms.addListener(_report);
  }
  final ApiClient Function(String server, String? key) _client;
  static const _ch = MethodChannel('coco/device');

  final SetupStore setup = SetupStore();
  final PermissionsState perms = PermissionsState();

  Link? link;
  bool restoring = true;

  /// True right after linking, so the app opens the permissions page once.
  bool justLinked = false;

  /// Opens the saved link. Only a key the server refuses ends it; without internet it stays.
  Future<void> restore() async {
    try {
      await setup.load();
      link = await Link.saved();
      if (link != null) {
        _startService();
        unawaited(check());
      }
    } finally {
      restoring = false;
      notifyListeners();
    }
  }

  /// Wakes the reader to tell the store how this phone is now. Every look at the permissions and every
  /// choice of senders ends here: the store must not wait for the 15 minute check-in to hear of it.
  void _report() {
    if (link != null) _ch.invokeMethod<void>('kick').catchError((_) {});
  }

  /// The app opened or came back to the front: the permissions are looked at again (they may have been
  /// changed in the phone's settings), and the server is asked whether the store still knows this phone.
  Future<void> check() async {
    final l = link;
    if (l == null) return;
    unawaited(perms.refresh());
    try {
      await _client(l.server, l.key).get('/v1/device/transfers');
    } on ApiError catch (e) {
      if (e.code == 'unauthorized' && link == l) {
        await _clear();
        notifyListeners();
      }
    }
  }

  /// The name of the store that made the code, to ask the merchant before linking.
  Future<String> storeOf(PairCode c) async => '${(await _client(c.server, null).post('/v1/device/pair/check', {'code': c.code}))['store']}';

  /// Links this phone. A phone linked to another store leaves it first, with everything it read.
  Future<void> pair(PairCode c) async {
    String name = '';
    try {
      name = await _ch.invokeMethod<String>('deviceName') ?? '';
    } on MissingPluginException {
      // not Android
    }
    final res = await _client(c.server, null).post('/v1/device/pair', {'code': c.code, 'name': name.trim().isEmpty ? tr('هاتف', 'Phone') : name.trim()});
    final next = Link(server: c.server, key: '${res['key']}', store: '${res['store']}');
    final old = link;
    if (old != null) _client(old.server, old.key).delete('/v1/device').ignore();
    await _open(next);
    justLinked = true;
    notifyListeners();
  }

  /// The trial of demo.dart: the app linked to its own sample store.
  bool get demo => link?.server == demoServer;
  Future<void> startDemo() async {
    await _open(Link(server: demoServer, key: 'trial', store: ''));
    notifyListeners();
  }

  Future<void> _open(Link next) async {
    await _clear();
    await _storage.write(key: _linkKey, value: jsonEncode(next.toJson()));
    link = next;
    _startService();
  }

  /// Leaves at once; the server is told in the background. Without internet the store sees the
  /// phone as silent and can remove it.
  Future<void> unlink() async {
    final l = link;
    if (l == null) return;
    _client(l.server, l.key).delete('/v1/device').ignore();
    await _clear();
    notifyListeners();
  }

  void _startService() {
    setup.syncSendersToPhone().ignore();
    _ch.invokeMethod<void>('startService').catchError((_) {});
  }

  Future<void> _clear() async {
    // Stop reading first, so no pass writes the log back after it is cleared.
    await _ch.invokeMethod<void>('stopService').catchError((_) {});
    await ReceiptLog.clear();
    await setup.clear();
    link = null;
    await _storage.delete(key: _linkKey);
  }
}
