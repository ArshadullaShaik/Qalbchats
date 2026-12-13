import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/support/exchange.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('phone runs both endpoints of a local encrypted exchange', (
    tester,
  ) async {
    await tester.pumpWidget(
      const Center(
        child: Text(
          'Qalb · Testing encryption',
          textDirection: TextDirection.ltr,
        ),
      ),
    );
    await exchange(testPeer(), testPeer()).timeout(const Duration(seconds: 20));
  });
}
