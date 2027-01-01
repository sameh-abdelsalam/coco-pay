import 'package:coco_pay/api/api_client.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// A server that answers from [answers] ("POST /v1/device/pair"), an [ApiError] is thrown.
class FakeApi extends ApiClient {
  FakeApi(this.answers, {String server = 'https://pay.example.com', String? key}) : super(server, key: key);
  final Map<String, Object Function(Map<String, dynamic>)> answers;
  final calls = <(String, Map<String, dynamic>)>[];

  Future<Map<String, dynamic>> _answer(String call, [Map<String, dynamic> body = const {}]) async {
    calls.add((call, body));
    final a = answers[call]?.call(body) ?? <String, dynamic>{};
    if (a is ApiError) throw a;
    return (a as Map).cast<String, dynamic>();
  }

  @override
  Future<Map<String, dynamic>> post(String path, Map<String, dynamic> body) => _answer('POST $path', body);
  @override
  Future<Map<String, dynamic>> put(String path, Map<String, dynamic> body) => _answer('PUT $path', body);
  @override
  Future<Map<String, dynamic>> delete(String path) => _answer('DELETE $path');
  @override
  Future<Map<String, dynamic>> get(String path) => _answer('GET $path');
}

void mockChannel(String name, Future<Object?> Function(MethodCall) handler) {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(MethodChannel(name), handler);
}

/// The phone's secure storage and device channel. Returns the device calls made.
List<MethodCall> mockPhone(Map<String, String> stored) {
  mockChannel('plugins.it_nomads.com/flutter_secure_storage', (call) async {
    final args = call.arguments as Map;
    if (call.method == 'write') stored['${args['key']}'] = '${args['value']}';
    if (call.method == 'read') return stored['${args['key']}'];
    if (call.method == 'delete') stored.remove('${args['key']}');
    return null;
  });
  final calls = <MethodCall>[];
  mockChannel('coco/device', (call) async {
    calls.add(call);
    return call.method == 'deviceName' ? 'Samsung A15' : null;
  });
  return calls;
}
