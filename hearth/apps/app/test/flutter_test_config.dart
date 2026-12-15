// Every test file runs with the app's bundled fonts loaded (M4 spec §7.1), so no test renders Ahem boxes.
import 'dart:async';

import 'support/fonts.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  await loadAppFonts();
  await testMain();
}
