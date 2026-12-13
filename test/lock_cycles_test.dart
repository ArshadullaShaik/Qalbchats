import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qalb_chats/main.dart';

void main() => registerLockCycles();

void registerLockCycles({bool measure = false}) {
  testWidgets('lock removes focused conversation on the first frame', (
    tester,
  ) async {
    if (!measure) {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }
    await tester.pumpWidget(Qalb(authenticate: () async => true));
    final samples = <int>[];
    for (var i = 0; i < (measure ? 50 : 5); i++) {
      await tester.tap(find.text('Unlock chats'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mira'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Draft $i');
      await tester.pump();
      final button = tester.getCenter(find.byTooltip('Lock chats'));
      final watch = Stopwatch()..start();
      await tester.tapAt(button);
      await tester.pump();
      watch.stop();
      expect(find.text('Chats are locked.'), findsOneWidget);
      expect(find.byType(Thread, skipOffstage: false), findsNothing);
      expect(find.byType(TextField, skipOffstage: false), findsNothing);
      samples.add(watch.elapsedMicroseconds);
      await tester.pumpAndSettle();
    }
    if (measure) {
      samples.sort();
      final p95 = samples[(samples.length * .95).ceil() - 1] / 1000;
      debugPrint('Tap to Flutter frame p95 over 50 locks = $p95 ms');
      expect(p95, lessThan(100));
    }
  });
}
