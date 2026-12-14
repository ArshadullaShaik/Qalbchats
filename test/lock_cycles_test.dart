import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qalb_chats/main.dart';

void main() {
  testWidgets('lock removes focused conversation on the first frame', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await runLockCycles(tester, 5);
  });
}

Future<List<int>> runLockCycles(WidgetTester tester, int count) async {
  await tester.pumpWidget(
    MaterialApp(home: ChatGate(authenticate: () async => true)),
  );
  final samples = <int>[];
  for (var i = 0; i < count; i++) {
    await tester.tap(find.text('Unlock chats'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mira'));
    await tester.pumpAndSettle();
    await tester.showKeyboard(find.byType(TextField));
    // Profile builds can ignore synthetic keyboard input from tester.enterText.
    final editor = tester.widget<EditableText>(find.byType(EditableText));
    editor.controller.text = 'Draft $i';
    await tester.pumpAndSettle();
    expect(editor.focusNode.hasPrimaryFocus, isTrue);
    expect(find.text('Draft $i'), findsOneWidget);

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
  return samples;
}
