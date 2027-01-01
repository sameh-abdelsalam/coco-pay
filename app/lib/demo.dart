import 'api/api_client.dart';
import 'language.dart';
import 'reader/background.dart';
import 'reader/receipts.dart';

/// The trial: the whole app with a sample store that lives on this phone. Messages are read by the
/// same reader and every transfer confirms a sample order; nothing leaves the phone.
const demoServer = 'https://trial.invalid';

/// The server of a link: the real one, or the sample store inside the app.
ApiClient clientFor(String server, String? key) => server == demoServer ? DemoApi() : ApiClient(server, key: key);

class DemoApi extends ApiClient {
  DemoApi() : super(demoServer);

  @override
  Future<Map<String, dynamic>> post(String path, Map<String, dynamic> body) async =>
      {'payment_id': 'trial', 'label': 'OR-${(body['last4'] as List?)?.firstOrNull ?? '1001'}'};
  @override
  Future<Map<String, dynamic>> put(String path, Map<String, dynamic> body) async => {};
  @override
  Future<Map<String, dynamic>> delete(String path) async => {};
  @override
  Future<Map<String, dynamic>> get(String path) async => {'data': const []};
}

const demoSender = 'VF-Cash';

/// A wallet's message as it arrives on a phone, with its own amount and number each time.
String demoMessage(DateTime now) {
  final amount = 250 + now.second * 5;
  final number = 100000000000 + now.millisecondsSinceEpoch % 100000000000;
  return tr(
    'تم استلام مبلغ $amount.00 جنيه من 01000000000. رقم العملية $number',
    'You have received EGP $amount.00 from 01000000000. Transaction number $number',
  );
}

/// Reads one sample message as a real one is read, and returns the transfer it became.
/// shortcut: written beside the background reader's own log; one saving at the same instant would
/// drop the sample. Give it to the phone's queue if the trial ever needs more.
Future<Receipt> readDemoMessage(String message, DateTime at) async {
  final reader = Reader(client: () async => DemoApi());
  final log = await ReceiptLog.load();
  reader.take(log, demoSender, message, at);
  await reader.send(log);
  await log.save();
  return log.receipts.firstWhere((r) => r.id == transferId(demoSender, message));
}
