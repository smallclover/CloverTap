import 'dart:async';
import 'dart:ui';

import 'package:agent_monitor/mobile_copy.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  MobileCopy.activeLocale = const Locale('zh', 'CN');
  await testMain();
}
