import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/support/exchange.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('phone runs both endpoints of a local encrypted exchange', (
    _,
  ) async {
    await exchange(testPeer(), testPeer());
  });
}
