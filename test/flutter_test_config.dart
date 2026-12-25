import 'dart:async';

import 'package:openfitbike/language.dart';

/// Most tests look for German texts, so their phone is a German one.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  language = Language.testPhone = Language.german;
  await testMain();
}
