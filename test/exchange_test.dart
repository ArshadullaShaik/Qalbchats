import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'support/exchange.dart';

void main() {
  test('only public bundles and encrypted messages cross the relay', () async {
    Request inspect(Request peer) => (command) async {
      final response = await peer(command);
      expect(command + response, isNot(contains('test request')));
      expect(command + response, isNot(contains('test reply')));
      return response;
    };
    await exchange(inspect(testPeer()), inspect(testPeer()));
  });

  test('wrong first identity and self-pairing fail', () async {
    final sender = testPeer();
    await expectLater(exchange(sender, sender), throwsStateError);
    final recipient = testPeer();
    final body = await sender(
      jsonEncode(['start', await recipient('["bundle"]')]),
    );
    await expectLater(
      recipient(jsonEncode(['reply', 'wrong', body])),
      throwsStateError,
    );
  });
}
