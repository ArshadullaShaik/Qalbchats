import 'package:flutter/widgets.dart';
import 'package:flutter_driver/driver_extension.dart';

import '../test/support/exchange.dart';

void main() {
  enableFlutterDriverExtension(handler: testPeer(), silenceErrors: true);
  runApp(
    const Center(
      child: Text('Qalb · Encryption test', textDirection: TextDirection.ltr),
    ),
  );
}
