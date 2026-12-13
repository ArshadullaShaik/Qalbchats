import 'dart:convert';

import 'package:libsignal_protocol_dart/libsignal_protocol_dart.dart';

import 'endpoint.dart';

/// The two test devices trust their attached development machine for pairing.
/// Only public pairing data, encrypted packets and status cross the driver.
Future<String> Function(String?) testPeer() {
  final install = Endpoint.install('peer');
  return (command) async {
    final local = await install;
    final keys = local.bundle;
    switch (jsonDecode(command!) as Object?) {
      case ['identity']:
        return keys.getIdentityKey().getFingerprint();
      case ['bundle']:
        return jsonEncode([
          keys.getRegistrationId(),
          base64Encode(keys.getPreKey()!.serialize()),
          base64Encode(keys.getSignedPreKey()!.serialize()),
          base64Encode(keys.getSignedPreKeySignature()!),
          base64Encode(keys.getIdentityKey().serialize()),
        ]);
      case ['start', String bundle]:
        // The fixture installs exactly one device and both key IDs are 1.
        if (jsonDecode(bundle) case [
          int id,
          String key,
          String signed,
          String signature,
          String identity,
        ]) {
          await local.connect(
            PreKeyBundle(
              id,
              1,
              1,
              Curve.decodePoint(base64Decode(key), 0),
              1,
              Curve.decodePoint(base64Decode(signed), 0),
              base64Decode(signature),
              IdentityKey.fromBytes(base64Decode(identity), 0),
            ),
          );
          return local.send('test request');
        }
      case ['reply', String fingerprint, String packet]:
        final envelope = jsonDecode(packet);
        final first = PreKeySignalMessage(base64Decode(envelope['body']));
        if (first.getIdentityKey().getFingerprint() != fingerprint) {
          throw StateError('Unexpected sender');
        }
        if (await local.receive(packet) == 'test request') {
          return local.send('test reply');
        }
      case ['finish', String packet]:
        if (await local.receive(packet) == 'test reply') return 'ok';
    }
    throw const FormatException('Invalid exchange');
  };
}

typedef Request = Future<String> Function(String);

Future<void> exchange(Request sender, Request recipient) async {
  final identity = await sender('["identity"]');
  if (identity == await recipient('["identity"]')) {
    throw StateError('Use two different devices');
  }
  final bundle = await recipient('["bundle"]');
  final packet = await sender(jsonEncode(['start', bundle]));
  final reply = await recipient(jsonEncode(['reply', identity, packet]));
  if (await sender(jsonEncode(['finish', reply])) != 'ok') {
    throw StateError('Encrypted reply failed');
  }
}
