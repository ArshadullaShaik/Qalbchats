import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qalb_chats/wifi_store.dart';
import 'package:qalb_chats/local_store.dart';

void main() {
  test(
    'two Wi-Fi clients discover, invite, exchange encrypted replies and block',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final suffix = DateTime.now().microsecondsSinceEpoch;
      final a = WifiStore('a.$suffix'), b = WifiStore('b.$suffix');
      addTearDown(a.close);
      addTearDown(b.close);
      final connected = b.updates.first.timeout(const Duration(seconds: 8));
      await a.connect();
      await b.connect();
      await connected;
      final denied = throwsA(isA<LocalError>());
      await expectLater(a.lookup(b.user), denied);
      await b.discover(b.user, true);
      await a.lookup('@${b.user.toUpperCase()}');
      final invite = b.updates.first.timeout(const Duration(seconds: 6));
      await a.change(a.user, b.user, 'invite');
      await invite;
      expect((await b.contacts(b.user))[a.user], 'received');
      await b.change(b.user, a.user, 'accept');
      await b.contacts(b.user);
      await a.contacts(a.user);
      final signal = b.updates.first.timeout(const Duration(seconds: 6));
      await a.send(a.user, b.user, 'hello');
      await signal;
      expect((await b.history(b.user, a.user)).single['text'], 'hello');
      await b.send(b.user, a.user, 'reply');
      expect((await a.history(a.user, b.user)).map((m) => m['text']), [
        'hello',
        'reply',
      ]);
      await b.change(b.user, a.user, 'block');
      await expectLater(a.lookup(b.user), denied);
      await expectLater(a.send(a.user, b.user, 'blocked'), denied);
    },
    skip: relayHost.isEmpty,
  );
}
