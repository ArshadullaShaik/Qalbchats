import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/lock_cycles_test.dart' as cycles;

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('lock removes a focused draft on the first frame', (
    tester,
  ) async {
    final samples = await cycles.runLockCycles(tester, kProfileMode ? 50 : 5);
    if (!kProfileMode) return;

    samples.sort();
    final p95 = samples[(samples.length * .95).ceil() - 1] / 1000;
    binding.reportData = {'cycles': samples.length, 'tapToFrameP95Ms': p95};
    debugPrint(
      'Tap to Flutter frame p95 over ${samples.length} locks = $p95 ms',
    );
    expect(p95, lessThan(100));
  });
}
