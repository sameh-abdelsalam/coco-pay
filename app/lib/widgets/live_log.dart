import 'dart:async';

import 'package:flutter/widgets.dart';

import '../reader/receipts.dart';

/// The transfers for a page that shows them: read again every 15 seconds while the app is in front, so
/// a match made meanwhile shows. Behind other apps nothing is read: the service keeps the app alive
/// all day, and the battery with it.
mixin LiveLog<T extends StatefulWidget> on State<T> {
  ReceiptLog? log;
  Timer? _timer;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onShow: _start, onHide: () => _timer?.cancel());
    ReceiptLog.saved.addListener(loadLog);
    _start();
  }

  @override
  void dispose() {
    _life.dispose();
    _timer?.cancel();
    ReceiptLog.saved.removeListener(loadLog);
    super.dispose();
  }

  void _start() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => loadLog());
    loadLog();
  }

  Future<void> loadLog() async {
    final read = await ReceiptLog.load();
    if (mounted) setState(() => log = read);
  }
}
