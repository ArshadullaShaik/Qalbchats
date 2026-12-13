import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:libsignal_protocol_dart/libsignal_protocol_dart.dart';

import 'support/endpoint.dart';

void main() {
  late Endpoint alice, bob;
  setUp(() async {
    alice = await Endpoint.install('bob');
    bob = await Endpoint.install('alice');
    await alice.connect(bob.bundle);
  });

  test(
    'offline first delivery, reply, out-of-order delivery and replay',
    () async {
      const text = 'Hello 🌍 नमस्ते';
      final queued = await alice.send(text);
      final packet = jsonDecode(queued) as Map<String, dynamic>;
      expect(packet.keys, unorderedEquals(['type', 'body']));
      expect(packet['type'], CiphertextMessage.prekeyType);
      final bytes = base64Decode(packet['body']);
      expect(utf8.decode(bytes, allowMalformed: true), isNot(contains(text)));
      expect(await bob.receive(queued), text);
      expect(await alice.receive(await bob.send('received')), 'received');
      final first = await alice.send('one');
      final second = await alice.send('two');
      expect(await bob.receive(second), 'two');
      expect(await bob.receive(first), 'one');
      await expectLater(
        bob.receive(first),
        throwsA(isA<DuplicateMessageException>()),
      );
    },
  );

  test('overlapping sends advance the session once per message', () async {
    await bob.receive(await alice.send('start'));
    await alice.receive(await bob.send('ready'));
    final packets = await Future.wait([alice.send('one'), alice.send('two')]);
    expect(await bob.receive(packets.first), 'one');
    expect(await bob.receive(packets.last), 'two');
  });

  test(
    'a fresh install needs pairing and cannot read earlier replies',
    () async {
      await bob.receive(await alice.send('initial'));
      final queued = await bob.send('before reinstall');
      final fresh = await Endpoint.install('bob');
      await expectLater(
        fresh.receive(queued),
        throwsA(isA<NoSessionException>()),
      );
      await expectLater(fresh.send('after reinstall'), throwsStateError);
      await expectLater(
        bob.connect(fresh.bundle),
        throwsA(isA<UntrustedIdentityException>()),
      );
      expect(await alice.receive(queued), 'before reinstall');
    },
  );

  test('overlapping receives still reject both replays', () async {
    await bob.receive(await alice.send('start'));
    await alice.receive(await bob.send('ready'));
    final first = await alice.send('one');
    final second = await alice.send('two');
    expect(await Future.wait([bob.receive(first), bob.receive(second)]), [
      'one',
      'two',
    ]);
    for (final wire in [first, second]) {
      await expectLater(
        bob.receive(wire),
        throwsA(isA<DuplicateMessageException>()),
      );
    }
  });

  test('send waits for a pending connection or first delivery', () async {
    final receiver = await Endpoint.install('bob');
    final (_, packet) = await (
      bob.connect(receiver.bundle),
      bob.send('hi'),
    ).wait;
    final (text, reply) = await (
      receiver.receive(packet),
      receiver.send('reply'),
    ).wait;
    expect(text, 'hi');
    expect(await bob.receive(reply), 'reply');
  });

  test(
    'altered authentication tag fails without consuming the valid packet',
    () async {
      await bob.receive(await alice.send('start'));
      final wire = await bob.send('reply');
      final packet = jsonDecode(wire);
      final body = base64Decode(packet['body']);
      body.last ^= 1;
      packet['body'] = base64Encode(body);
      final rejected = expectLater(
        alice.receive(jsonEncode(packet)),
        throwsA(isA<Exception>()),
      );
      expect(await alice.receive(wire), 'reply');
      await rejected;
    },
  );

  test(
    'replacement identity cannot silently replace the trusted peer',
    () async {
      final replacement = await Endpoint.install('alice');
      await expectLater(
        alice.connect(replacement.bundle),
        throwsA(isA<UntrustedIdentityException>()),
      );
      final wire = await alice.send('original recipient');
      await expectLater(replacement.receive(wire), throwsA(isA<Exception>()));
      expect(await bob.receive(wire), 'original recipient');
    },
  );

  test('no fallback when session or ciphertext is missing', () async {
    await expectLater(bob.send('no session'), throwsStateError);
    final valid = await alice.send('valid');
    for (final wire in [
      'not JSON',
      '{"body":"plain text"}',
      '{"type":3,"body":""}',
      '{"type":2,"body":"not base64"}',
      '{"type":2,"body":"AA=="}',
      '{"type":4,"body":"AAAAAAAAAAAAAAAA"}',
      jsonEncode({...jsonDecode(valid), 'text': 'unexpected'}),
    ]) {
      await expectLater(bob.receive(wire), throwsFormatException);
    }
    expect(await bob.receive(valid), 'valid');
  });
}
