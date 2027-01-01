import 'dart:async';

import 'package:coco_pay/language.dart';

/// The tests read the Arabic screens; a test of the English ones says so itself.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  forcedArabic = true;
  await testMain();
}
