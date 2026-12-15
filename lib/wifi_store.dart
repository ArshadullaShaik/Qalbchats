import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import 'local_store.dart';

const relayHost = String.fromEnvironment('QALB_HOST');
const relayCert = String.fromEnvironment('QALB_CERT');

// A test identity belongs to one local account on one device.
class WifiStore extends LocalStore {
  WifiStore(this.user);
  final String user;
  final _random = Random.secure();
  final _exchange = X25519();
  final _cipher = AesGcm.with256bits();
  // Only the development relay's exact certificate is trusted.
  late final _pin = ascii
      .decode(base64Decode(relayCert))
      .split('\n')
      .where((line) => !line.startsWith('-----'))
      .join()
      .trim();
  late final _client =
      HttpClient(context: SecurityContext(withTrustedRoots: false))
        ..connectionTimeout = const Duration(seconds: 5)
        ..badCertificateCallback = (cert, host, port) =>
            '$host:$port' == relayHost &&
            base64Encode(cert.der) == _pin &&
            DateTime.now().isAfter(cert.startValidity) &&
            DateTime.now().isBefore(cert.endValidity);
  late final SimpleKeyPair _pair;
  late final Map<String, dynamic> _credentials;
  late String _id;
  String _token = '';
  final _peers = <String, Map<String, dynamic>>{};
  WebSocket? _socket;
  bool _closed = false;
  final _updates = StreamController<void>.broadcast();
  Stream<void> get updates => _updates.stream;
  List<int> _bytes(int count) =>
      List.generate(count, (_) => _random.nextInt(256));

  Future<bool> connect() async {
    final key = 'wifi.keys.$user';
    var saved = await LocalStore.storage.read(key: key);
    if (saved == null) {
      saved = jsonEncode({
        'secret': base64Encode(_bytes(32)),
        'seed': base64Encode(_bytes(32)),
      });
      await LocalStore.storage.write(key: key, value: saved);
    }
    final config = jsonDecode(saved);
    _pair = await _exchange.newKeyPairFromSeed(base64Decode(config['seed']));
    _credentials = {
      'name': user,
      'secret': config['secret'],
      'key': base64Encode((await _pair.extractPublicKey()).bytes),
    };
    final enabled = await _login();
    unawaited(_listen());
    return enabled;
  }

  Future<bool> _login() async {
    final result = await _request('/device', _credentials);
    _token = result['token'];
    _id = result['id'];
    return result['visible'];
  }

  Future<Map<String, dynamic>> _request(
    String path, [
    Map<String, dynamic>? data,
    bool retry = true,
  ]) async {
    final request = await _client.openUrl(
      data == null ? 'GET' : 'POST',
      Uri.parse('https://$relayHost$path'),
    );
    request.followRedirects = false;
    if (path != '/device') {
      request.headers.set('Authorization', 'Bearer $_token');
    }
    if (data != null) {
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(data));
    }
    final response = await request.close().timeout(const Duration(seconds: 8));
    final body = await response
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 8));
    switch (response.statusCode) {
      case 200:
        return jsonDecode(body);
      case 204:
        return {};
      case 401:
        if (retry && path != '/device') {
          await _login();
          return _request(path, data, false);
        }
      case 404:
        throw const LocalError(
          'No match. Check the spelling and ask them to enable Wi-Fi and invitations.',
        );
      case 409:
        throw LocalError(
          path == '/device'
              ? 'This username is linked to another phone. Choose a different test account.'
              : 'Request unavailable. Refresh contacts and try again.',
        );
      case 429:
        throw const LocalError('Too many requests. Wait a moment and retry.');
    }
    throw const LocalError('Wi-Fi request failed. Check the server and retry.');
  }

  Future<void> _listen() async {
    while (!_closed) {
      try {
        final ws = await WebSocket.connect(
          'wss://$relayHost/events',
          headers: {'Authorization': 'Bearer $_token'},
          customClient: _client,
        ).timeout(const Duration(seconds: 8));
        if (_closed) {
          await ws.close();
          return;
        }
        _socket = ws;
        ws.pingInterval = const Duration(seconds: 20);
        _updates.add(null);
        await for (final _ in ws) {
          if (!_closed) _updates.add(null);
        }
      } catch (_) {
        // Reconnect after losing Wi-Fi. An authenticated refresh renews expired sessions.
      }
      if (_closed) return;
      await Future<void>.delayed(const Duration(seconds: 4));
      if (!_closed) {
        try {
          await _login();
        } catch (_) {}
      }
    }
  }

  void close() {
    _closed = true;
    _socket?.close();
    _client.close(force: true);
    _updates.close();
  }

  @override
  Future<void> discover(String user, bool on) async {
    await _request('/discovery', {'visible': on});
  }

  Future<List<Map<String, dynamic>>> _pages(String path) async {
    final all = <Map<String, dynamic>>[];
    String? cursor;
    do {
      final sep = path.contains('?') ? '&' : '?';
      final page = await _request(
        cursor == null ? path : '$path${sep}cursor=$cursor',
      );
      all.addAll((page['items'] as List).cast<Map<String, dynamic>>());
      cursor = page['cursor'];
    } while (cursor != null);
    return all;
  }

  @override
  Future<Map<String, String>> contacts(String user) async {
    final items = await _pages('/contacts');
    _peers.clear();
    for (final item in items) {
      if (item['name'] != null) _peers[item['name']] = item;
    }
    return _peers.map((name, item) => MapEntry(name, item['state'] as String));
  }

  Future<String> lookup(String input) async {
    final name = username(input);
    final error = usernameError(name);
    if (error != null) throw LocalError(error);
    if (name == user) {
      throw const LocalError('Enter the other phone’s username.');
    }
    return (await _request('/lookup?name=$name'))['id'];
  }

  @override
  Future<void> change(String user, String peer, String action) async {
    final id = action == 'invite' ? await lookup(peer) : _peers[peer]?['peer'];
    if (id == null) throw const LocalError('Refresh contacts and try again.');
    await _request('/$action', {'peer': id});
  }

  // Each side derives the same key. No private keys or message text go to the relay.
  Future<SecretKey> _key(String peer) async {
    final profile = _peers[peer]!;
    final public = SimplePublicKey(
      base64Decode(profile['key']),
      type: KeyPairType.x25519,
    );
    final shared = await _exchange.sharedSecretKey(
      keyPair: _pair,
      remotePublicKey: public,
    );
    final ids = [_id, profile['peer'] as String]..sort();
    return Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: shared,
      info: utf8.encode('qalb-wifi-v1/${ids.join("/")}'),
    );
  }

  @override
  Future<void> send(String user, String peer, String text) async {
    if (text.trim().isEmpty || text.length > 2000) {
      throw const LocalError('Use 1–2,000 characters.');
    }
    final bytes = _bytes(16);
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    final id = [
      hex.substring(0, 8),
      hex.substring(8, 12),
      hex.substring(12, 16),
      hex.substring(16, 20),
      hex.substring(20),
    ].join('-');
    final box = await _cipher.encrypt(
      utf8.encode(text),
      secretKey: await _key(peer),
      aad: utf8.encode('$_id/$id'),
    );
    await _request('/messages', {
      'peer': _peers[peer]!['peer'],
      'id': id,
      'type': 4,
      'body': base64Encode(box.concatenation()),
    });
  }

  @override
  Future<List<Map<String, dynamic>>> history(String user, String peer) async {
    final id = _peers[peer]!['peer'];
    final items = await _pages('/inbox?peer=$id&both=1');
    items.sort((a, b) => (a['createdAt'] as int).compareTo(b['createdAt']));
    final key = await _key(peer);
    final messages = <Map<String, dynamic>>[];
    for (final item in items) {
      final box = SecretBox.fromConcatenation(
        base64Decode(item['body']),
        nonceLength: 12,
        macLength: 16,
      );
      final clear = await _cipher.decrypt(
        box,
        secretKey: key,
        aad: utf8.encode('${item["peer"]}/${item["id"]}'),
      );
      messages.add({
        'from': item['peer'] == _id ? user : peer,
        'text': utf8.decode(clear),
        'time': DateTime.fromMillisecondsSinceEpoch(
          item['createdAt'],
          isUtc: true,
        ).toIso8601String(),
      });
    }
    return messages;
  }
}
