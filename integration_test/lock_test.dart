import 'package:integration_test/integration_test.dart';

import '../test/lock_cycles_test.dart' as cycles;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  cycles.registerLockCycles(measure: true);
}
