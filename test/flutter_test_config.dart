import 'dart:async';

import 'package:google_fonts/google_fonts.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  // Prevent google_fonts from attempting network fetches under flutter_test.
  GoogleFonts.config.allowRuntimeFetching = false;
  await testMain();
}
