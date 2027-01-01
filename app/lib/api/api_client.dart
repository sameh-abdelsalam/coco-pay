import 'dart:convert';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:http/http.dart' as http;

import '../language.dart';

/// This app's version, sent with the phone's report (keep it equal to pubspec.yaml).
const appVersion = '0.2.0';

/// A server must be https: the phone's key and the transfers go to it. The only exception is a
/// local server in a debug build (the emulator, this computer).
bool serverAllowed(String server, {bool debug = kDebugMode}) {
  final uri = Uri.tryParse(server);
  if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) return false;
  if (uri.scheme == 'https') return true;
  const local = {'localhost', '127.0.0.1', '10.0.2.2'};
  return debug && uri.scheme == 'http' && local.contains(uri.host);
}

/// What the server, or the lack of one, answered. [message] is Arabic, for the merchant.
class ApiError implements Exception {
  ApiError(this.code, {this.status = 0});
  final String code;

  /// The HTTP status, 0 when the server never answered (no internet, timeout).
  final int status;

  String get message => switch (code) {
        'network' => tr('تعذّر الاتصال بالخادم. تحقق من الإنترنت ثم حاول مجددًا.', 'The server could not be reached. Check the internet and try again.'),
        'bad_code' => tr('الكود غير صحيح أو انتهت مدته. أنشئ كودًا جديدًا من لوحة المتجر.', 'The code is wrong or has expired. Make a new one in the store dashboard.'),
        'unauthorized' => tr('أُلغي ربط هذا الهاتف من المتجر. اربطه من جديد.', 'The store unlinked this phone. Link it again.'),
        'too_many_phones' => tr('وصل المتجر إلى الحد الأقصى من الهواتف. ألغِ ربط هاتف قديم أولًا.', 'The store has reached its limit of phones. Unlink an old one first.'),
        'slow_down' => tr('محاولات كثيرة. انتظر دقيقة ثم حاول مرة أخرى.', 'Too many tries. Wait a minute and try again.'),
        _ => tr('الخادم لا يرد الآن. حاول بعد قليل.', 'The server is not answering now. Try again shortly.'),
      };

  @override
  String toString() => code;
}

/// A CoCo Pay server (server/ in this repository), with this phone's key once it is linked.
class ApiClient {
  ApiClient(this.server, {this.key, http.Client? client}) : _http = client ?? http.Client() {
    if (!serverAllowed(server)) throw StateError('The server must be an https address.');
  }
  final String server;
  final String? key;
  final http.Client _http;

  Future<Map<String, dynamic>> post(String path, Map<String, dynamic> body) => _send('POST', path, body);
  Future<Map<String, dynamic>> put(String path, Map<String, dynamic> body) => _send('PUT', path, body);
  Future<Map<String, dynamic>> delete(String path) => _send('DELETE', path);
  Future<Map<String, dynamic>> get(String path) => _send('GET', path);

  Future<Map<String, dynamic>> _send(String method, String path, [Map<String, dynamic>? body]) async {
    final http.Response res;
    try {
      final req = http.Request(method, Uri.parse('$server$path'))
        ..headers['Content-Type'] = 'application/json'
        ..followRedirects = false; // the key goes to the linked server only
      if (key != null) req.headers['Authorization'] = 'Bearer $key';
      if (body != null) req.body = jsonEncode(body);
      res = await Future(() async => http.Response.fromStream(await _http.send(req))).timeout(const Duration(seconds: 20));
    } catch (_) {
      throw ApiError('network');
    }
    Object? answer;
    try {
      answer = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      answer = null;
    }
    if (res.statusCode == 200 && answer is Map<String, dynamic>) return answer;
    final error = answer is Map && answer['error'] is Map ? answer['error'] as Map : const {};
    throw ApiError('${error['code'] ?? 'server'}', status: res.statusCode);
  }
}
