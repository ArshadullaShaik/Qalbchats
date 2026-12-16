import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qalb_chats/main.dart';
import 'package:qalb_chats/local_store.dart';
import 'package:qalb_chats/sudoku.dart';

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  const password = 'test passphrase 42';
  final rejected = throwsA(isA<LocalError>());

  test('password length counts Unicode characters and ignores padding for the minimum', () {
    expect(passwordError(' abcde '), isNotNull);
    expect(passwordError('😀😀😀'), isNotNull);
    expect(passwordError('abcdef'), isNull);
    expect(passwordError('a' * 128), isNull);
    expect(passwordError('a' * 129), isNotNull);
  });

  test('registration and recovery share the six-character minimum', () async {
    final store = LocalStore();
    await expectLater(store.create('ada', 'Ab3!z'), rejected);
    final code = await store.create('ada', 'Ab3!zx');
    await store.login('ada', 'Ab3!zx');
    await expectLater(store.create('ada', 'short', recovery: code), rejected);
    await store.create('ada', 'Xy4!ab', recovery: code);
    await store.login('ada', 'Xy4!ab');
  });

  test('handles allow single characters and separated periods', () {
    expect(username(' @Maya.L_42 '), 'maya.l_42');
    for (final value in ['a', '1', '_', '_a.b_2', 'a' * 30]) {
      expect(usernameError(value), isNull);
    }
    for (final value in [
      '',
      '@@abc',
      '.a',
      'a.',
      'a..b',
      'a b',
      'a:b',
      'a-b',
      'a' * 31,
    ]) {
      expect(usernameError(username(value)), isNotNull, reason: value);
    }
  });

  test('dotted handles are case insensitive across account actions', () async {
    final store = LocalStore();
    final code = await store.create('@Maya.L', password);
    await expectLater(store.create('maya.l', password), rejected);
    await store.create('MAYA.L', password, recovery: code);
    await store.login('@maya.l', password);
  });

  test('dotted pairs stay separate and old messages remain readable', () async {
    FlutterSecureStorage.setMockInitialValues({
      'links': '{"alice.bob":"accepted"}',
      'messages.alice.bob': '[{"text":"old"}]',
      'account.c': '{}',
      'account.b.c': '{}',
    });
    final store = LocalStore();
    for (final (user, peer) in [('a.b', 'c'), ('a', 'b.c')]) {
      await store.discover(peer, true);
      await store.change(user, '@${peer.toUpperCase()}', 'invite');
      expect(await store.contacts(peer), {user: 'received'});
      await store.change(peer, user, 'accept');
      await store.send(user, peer, user);
    }
    expect((await store.history('c', 'a.b')).single['text'], 'a.b');
    expect((await store.history('b.c', 'a')).single['text'], 'a');
    expect(await store.contacts('alice'), {'bob': 'accepted'});
    expect((await store.history('bob', 'alice')).single['text'], 'old');
  });

  test(
    'local login and recovery rotate credentials without storing passwords',
    () async {
      final store = LocalStore();
      final user = username(' Alice ');
      final code = await store.create(user, password);
      expect(user, 'alice');
      final record = await LocalStore.storage.read(key: 'account.alice');
      expect(record, isNot(contains(password)));
      expect(record, isNot(contains(code)));
      await expectLater(store.create(user, password), rejected);
      await expectLater(store.login(user, 'wrong'), rejected);
      await store.login(user, password);
      final replacement = await store.create(
        user,
        'new test passphrase',
        recovery: code,
      );
      expect(replacement, isNot(code));
      await expectLater(store.create(user, password, recovery: code), rejected);
      await expectLater(store.login(user, password), rejected);
      await store.login(user, 'new test passphrase');
    },
  );

  test('invites are opt-in and require acceptance before sending', () async {
    final store = LocalStore();
    await store.create('bob', password);
    await store.create('accepted', password);
    await expectLater(store.change('accepted', 'bob', 'invite'), rejected);
    await store.discover('bob', true);
    await store.change('accepted', 'bob', 'invite');
    expect((await store.contacts('bob'))['accepted'], 'received');
    await expectLater(store.send('accepted', 'bob', 'test'), rejected);
    await expectLater(store.change('accepted', 'bob', 'accept'), rejected);
    await store.change('bob', 'accepted', 'accept');
    await store.send('accepted', 'bob', 'hello');
    expect((await store.history('bob', 'accepted')).single['text'], 'hello');
    await store.change('bob', 'accepted', 'block');
    await expectLater(store.send('accepted', 'bob', 'blocked'), rejected);
    await expectLater(store.history('bob', 'accepted'), rejected);
  });

  test('all levels preserve givens, undo, restore and solve', () {
    for (final level in Level.values) {
      final p = Puzzle.fresh(level);
      expect(p.cells.where((n) => n != 0).length, level.clues);
      p.selected = p.cells.indexWhere((n) => n != 0);
      p.enter(0);
      expect(p.cells.join(), p.givens);
      p.selected = p.cells.indexOf(0);
      p.hint();
      expect(p.cells.join(), isNot(p.givens));
      p.undo();
      expect(p.cells.join(), p.givens);
      p.hint();
      final saved = Puzzle.restore(p.encode());
      expect(saved.cells, p.cells);
      for (int i = 0; i < 81; i++) {
        saved.hint();
      }
      expect(saved.done, true);
      for (int i = 0; i < 81; i++) {
        expect(saved.conflict(i), false);
      }
    }
  });

  testWidgets(
    'registration identifies each invalid field and accepts corrections',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(360, 800);
      addTearDown(t.view.reset);
      await t.pumpWidget(Qalb(authenticate: () async => true));
      await t.tap(find.text('Create account'));
      await t.pumpAndSettle();
      final fields = find.byType(TextFormField);
      await t.enterText(fields.first, 'Test User');
      await t.enterText(fields.last, 'short');
      await t.pumpAndSettle();
      expect(
        find.descendant(
          of: fields.first,
          matching: find.textContaining('Username must'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: fields.last,
          matching: find.textContaining('Password needs'),
        ),
        findsOneWidget,
      );
      await t.enterText(fields.first, '@Test.User_42');
      await t.enterText(fields.last, 'Az9!bc');
      await t.pumpAndSettle();
      expect(find.textContaining('Username must'), findsNothing);
      expect(find.textContaining('Password needs'), findsNothing);
      final submit = t
          .widget<FilledButton>(find.byType(FilledButton))
          .onPressed!;
      await t.runAsync(submit as Future<void> Function());
      await t.pumpAndSettle();
      expect(find.text('I saved my code'), findsOneWidget);
    },
  );

  testWidgets('login page opens registration and recovery', (t) async {
    await t.pumpWidget(Qalb(authenticate: () async => true));
    expect(find.text('Sign in'), findsOneWidget);
    await t.tap(find.text('Create account'));
    await t.pumpAndSettle();
    expect(find.text('Back to sign in'), findsOneWidget);
    await t.tap(find.text('Back to sign in'));
    await t.pumpAndSettle();
    await t.tap(find.text('Forgot password?'));
    await t.pumpAndSettle();
    expect(find.text('Recovery code'), findsOneWidget);
  });

  testWidgets('Sudoku saves edits per account on a small screen', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 760);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Sudoku(user: 'alice')),
      ),
    );
    await t.pumpAndSettle();
    final initial = Puzzle.restore(
      (await LocalStore.storage.read(key: 'sudoku.alice'))!,
    );
    final index = initial.cells.indexOf(0);
    await t.tap(find.byKey(ValueKey('cell-$index')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('digit-4')));
    await t.pumpAndSettle();
    expect(
      Puzzle.restore((await LocalStore.storage.read(key: 'sudoku.alice'))!)
          .cells[index],
      4,
    );
    expect(await LocalStore.storage.read(key: 'sudoku.bob'), isNull);
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(
      Puzzle.restore((await LocalStore.storage.read(key: 'sudoku.alice'))!)
          .cells[index],
      0,
    );
  });

  testWidgets(
    'signed-in users can play, lock chats by switching tabs, and sign out',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 840);
      addTearDown(t.view.reset);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.runAsync(() => LocalStore().create('alice', password));
      var prompts = 0;
      await t.pumpWidget(Qalb(authenticate: () async => ++prompts > 1));
      await t.enterText(find.byType(TextFormField).first, 'Alice');
      await t.enterText(find.byType(TextFormField).last, password);
      final signIn = t
          .widget<FilledButton>(find.byType(FilledButton))
          .onPressed!;
      await t.runAsync(signIn as Future<void> Function());
      await t.pumpAndSettle();
      expect(find.byType(Sudoku), findsOneWidget);
      Future<void> tap(String label) async {
        await t.tap(find.text(label).last);
        await t.pumpAndSettle();
      }

      await t.enterText(find.byType(TextField), '1204');
      await t.pumpAndSettle();
      expect(find.text('Use only digits 1–9.'), findsOneWidget);
      await t.enterText(find.byType(TextField), '1234');
      await t.pumpAndSettle();
      await tap('Save');
      expect(await LocalStore.storage.read(key: 'shortcut.alice'), '1234');
      expect(await LocalStore.storage.read(key: 'shortcut.bob'), isNull);
      final before = await LocalStore.storage.read(key: 'sudoku.alice');
      Future<void> digits(String value) async {
        for (final digit in value.split('')) {
          await t.tap(find.byKey(ValueKey('digit-$digit')));
          await t.pump();
        }
        await t.pumpAndSettle();
      }

      await digits('1235');
      expect(find.textContaining('No match'), findsOneWidget);
      await digits('12');
      await t.pump(const Duration(seconds: 4));
      expect(find.textContaining('● ● ○ ○'), findsOneWidget);
      await t.pump(const Duration(seconds: 7));
      expect(find.textContaining('Timed out'), findsOneWidget);
      expect(prompts, 0);
      await digits('1234');
      expect(prompts, 1);
      expect(find.text('Mira'), findsNothing);
      await tap('Sudoku');
      await digits('1234');
      expect(prompts, 2);
      expect(find.text('Mira'), findsOneWidget);
      expect(await LocalStore.storage.read(key: 'sudoku.alice'), before);
      await tap('Sudoku');
      await tap('Chats');
      await tap('Unlock chats');
      expect(find.text('Mira'), findsOneWidget);
      await tap('Sudoku');
      await tap('Chats');
      expect(find.text('Mira'), findsNothing);
      expect(find.text('Unlock chats'), findsOneWidget);
      if (const String.fromEnvironment('QALB_HOST').isNotEmpty) {
        await tap('Unlock chats');
        await t.tap(find.byTooltip('Contacts'));
        await t.pumpAndSettle();
        await tap('Open Wi-Fi test in Account');
        expect(find.text('Wi-Fi test'), findsOneWidget);
      } else {
        await tap('Account');
      }
      expect(find.text('@alice'), findsOneWidget);
      await tap('Sudoku chat shortcut');
      await tap('Turn off');
      expect(await LocalStore.storage.read(key: 'shortcut.alice'), '');
      await tap('Sign out');
      expect(find.text('Sign in'), findsOneWidget);
    },
  );
}
