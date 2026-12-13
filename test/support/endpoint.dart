import 'dart:convert';
import 'package:libsignal_protocol_dart/libsignal_protocol_dart.dart';

/// One new install for one conversation. No persistence or network access.
class Endpoint {
  Endpoint._(this._store, this.peer, this.bundle);
  final InMemorySignalProtocolStore _store;
  final SignalProtocolAddress peer;
  final PreKeyBundle bundle;
  late final _cipher = SessionCipher.fromStore(_store, peer);

  static Future<Endpoint> install(String peerName) async {
    final identity = generateIdentityKeyPair();
    final registration = generateRegistrationId(false);
    final store = InMemorySignalProtocolStore(identity, registration);
    final key = generatePreKeys(1, 1).single;
    final signed = generateSignedPreKey(identity, 1);
    await store.storePreKey(key.id, key);
    await store.storeSignedPreKey(signed.id, signed);
    return Endpoint._(store, SignalProtocolAddress(peerName,1),
      PreKeyBundle(registration,1,key.id,key.getKeyPair().publicKey,
        signed.id,signed.getKeyPair().publicKey,signed.signature,identity.getPublicKey()));
  }

  Future<void> connect(PreKeyBundle remote) =>
    SessionBuilder.fromSignalStore(_store,peer).processPreKeyBundle(remote);

  Future<String> send(String text) async {
    final packet = await _cipher.encrypt(utf8.encode(text));
    return jsonEncode({'type':packet.getType(),'body':base64Encode(packet.serialize())});
  }

  Future<String> receive(String wire) async {
    final packet = jsonDecode(wire);
    if(packet case {'type':int type,'body':String body}) {
      final bytes = base64Decode(body);
      final clear = switch(type) {
        CiphertextMessage.prekeyType => await _cipher.decrypt(PreKeySignalMessage(bytes)),
        CiphertextMessage.whisperType => await _cipher.decryptFromSignal(SignalMessage.fromSerialized(bytes)),
        _ => throw const FormatException('Unsupported encrypted message'),
      };
      return utf8.decode(clear);
    }
    throw const FormatException('Invalid message');
  }
}
