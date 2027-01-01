import 'package:flutter/services.dart';

/// Who sends SMS to this phone (MainActivity.kt, channel "coco/device"). Android only.
class SmsSender {
  const SmsSender({required this.address, required this.lastBody, required this.lastDate, required this.count});
  final String address;
  final String lastBody;
  final DateTime lastDate;
  final int count;

  factory SmsSender.fromMap(Map m) => SmsSender(
        address: '${m['address'] ?? ''}',
        lastBody: '${m['lastBody'] ?? ''}',
        lastDate: DateTime.fromMillisecondsSinceEpoch((m['lastDate'] as num?)?.toInt() ?? 0),
        count: (m['count'] as num?)?.toInt() ?? 0,
      );

  /// Looks like a wallet or a bank (shown first in the list).
  bool get likelyWallet {
    final a = address.toLowerCase();
    final b = lastBody.toLowerCase();
    const names = ['vf-cash', 'vfcash', 'vodafone', 'instapay', 'etisalat', 'e&', 'orange', 'we pay', 'cib', 'nbe', 'banque', 'bank'];
    const words = ['استلام', 'تم تحويل', 'تحويل', 'رصيد', 'المبلغ', 'عملية', 'received', 'transaction'];
    return names.any(a.contains) || words.any(b.contains);
  }
}

/// The senders in the phone's SMS inbox, wallets and banks first, then the newest.
Future<List<SmsSender>> smsSenders() async {
  try {
    final list = await const MethodChannel('coco/device').invokeListMethod<Map>('smsSenders') ?? const [];
    final senders = list.map(SmsSender.fromMap).where((s) => s.address.isNotEmpty).toList();
    senders.sort((a, b) => a.likelyWallet == b.likelyWallet ? b.lastDate.compareTo(a.lastDate) : (a.likelyWallet ? -1 : 1));
    return senders;
  } on MissingPluginException {
    return const [];
  }
}
