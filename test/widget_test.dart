import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qalb_chats/main.dart';

void main() {
  Future<void> open(WidgetTester tester, Future<bool> Function() auth) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(MaterialApp(home: ChatGate(authenticate: auth)));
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
    await tester.tap(find.text('Unlock chats'));
    await tester.pumpAndSettle();
    expect(find.byType(Thread), findsNothing);
    await tester.tap(find.text('Mira'));
    await tester.pumpAndSettle();
    expect(find.text('Test message'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
  });

  testWidgets('compact conversation has audio and a working back button', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.reset);
    await open(tester, () async => true);
    await tester.tap(find.text('Mira'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Play sample'), findsOneWidget);
    expect(find.text('0:08'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(Thread), findsNothing);
    expect(find.text('Dev'), findsOneWidget);
  });

  testWidgets('landscape composer stays above the keyboard', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(740, 360);
    addTearDown(tester.view.reset);
    await open(tester, () async => true);
    await tester.tap(find.text('Mira'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'A draft');
    tester.view.viewInsets = const FakeViewPadding(bottom: 200);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      tester
          .widget<TextField>(find.byType(TextField))
          .enableIMEPersonalizedLearning,
      isFalse,
    );
    expect(
      tester.getRect(find.byType(TextField)).bottom,
      lessThanOrEqualTo(160),
    );
    await tester.tap(find.byTooltip('Send locally'));
    await tester.pumpAndSettle();
    expect(find.text('A draft'), findsOneWidget);
  });

  testWidgets('successful prompt waits for focus to return', (tester) async {
    final result = Completer<bool>();
    await open(tester, () => result.future);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    result.complete(true);
    await tester.pump();
    expect(find.text('Mira'), findsNothing);
    expect(find.text('Checking…'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Mira'), findsOneWidget);
  });

  testWidgets('hidden invalidates success received before focus returns', (
    tester,
  ) async {
    final result = Completer<bool>();
    await open(tester, () => result.future);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    result.complete(true);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Mira'), findsNothing);
    expect(find.text('Unlock chats'), findsOneWidget);
  });

  testWidgets('cancelled authentication allows a retry', (tester) async {
    var attempts = 0;
    await open(tester, () async => ++attempts == 2);
    expect(find.text('Mira'), findsNothing);
    await tester.tap(find.text('Unlock chats'));
    await tester.pumpAndSettle();
    expect(find.text('Mira'), findsOneWidget);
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
