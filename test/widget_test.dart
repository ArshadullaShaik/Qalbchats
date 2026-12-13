import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qalb_chats/main.dart';

void main() {
  Future<void> open(WidgetTester tester, Future<bool> Function() auth) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(Qalb(authenticate: auth));
    expect(find.text('Mira'), findsNothing);
    await tester.tap(find.text('Unlock chats'));
    await tester.pumpAndSettle();
  }

  testWidgets('manual lock removes conversation and discards draft', (
    tester,
  ) async {
    await open(tester, () async => true);
    await tester.tap(find.text('Mira'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Test message');
    await tester.tap(find.byTooltip('Send locally'));
    await tester.pump();
    expect(find.text('Test message'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Unsent');
    await tester.tap(find.byTooltip('Lock chats'));
    await tester.pump();
    expect(find.text('Test message'), findsNothing);
    expect(find.text('Unsent'), findsNothing);
    expect(find.text('Unlock chats'), findsOneWidget);
  });

  testWidgets('failed device authentication keeps inbox locked', (
    tester,
  ) async {
    await open(tester, () async => throw StateError('Unavailable'));
    expect(find.text('Mira'), findsNothing);
    expect(find.text('Unlock chats'), findsOneWidget);
  });

  testWidgets('background invalidates a pending unlock', (tester) async {
    final result = Completer<bool>();
    await open(tester, () => result.future);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    result.complete(true);
    await tester.pumpAndSettle();
    expect(find.text('Mira'), findsNothing);
    expect(find.text('Unlock chats'), findsOneWidget);
  });

  testWidgets('loss of focus locks the inbox', (tester) async {
    await open(tester, () async => true);
    expect(find.text('Mira'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Mira'), findsNothing);
  });
}
