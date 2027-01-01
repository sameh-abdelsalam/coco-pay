import 'package:coco_pay/api/api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('a server must be https, local http only in debug', () {
    expect(serverAllowed('https://pay.example.com', debug: false), isTrue);
    expect(serverAllowed('http://pay.example.com', debug: true), isFalse);
    expect(serverAllowed('http://10.0.2.2:8080', debug: false), isFalse);
    expect(serverAllowed('http://10.0.2.2:8080', debug: true), isTrue);
    expect(serverAllowed('https://pay.example.com@evil.example', debug: true), isFalse);
    expect(serverAllowed('', debug: true), isFalse);
  });

  test('the key is sent, and what the server refuses is told in Arabic', () async {
    late http.Request sent;
    final api = ApiClient('https://pay.example.com', key: 'dk_1', client: MockClient((r) async {
      sent = r;
      return http.Response('{"error":{"code":"bad_code","message":"no"}}', 404);
    }));
    await expectLater(api.post('/v1/device/pair', {'code': 'x'}), throwsA(isA<ApiError>().having((e) => e.code, 'code', 'bad_code').having((e) => e.message, 'message', contains('الكود'))));
    expect(sent.headers['Authorization'], 'Bearer dk_1');
    expect('${sent.url}', 'https://pay.example.com/v1/device/pair');
  });

  test('no internet, and a page that is not the server, are errors', () async {
    final down = ApiClient('https://pay.example.com', client: MockClient((_) async => throw http.ClientException('down')));
    await expectLater(down.get('/x'), throwsA(isA<ApiError>().having((e) => e.code, 'code', 'network')));
    final portal = ApiClient('https://pay.example.com', client: MockClient((_) async => http.Response('<html>', 200)));
    await expectLater(portal.get('/x'), throwsA(isA<ApiError>().having((e) => e.code, 'code', 'server')));
  });
}
