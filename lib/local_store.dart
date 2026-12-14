import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class LocalError implements Exception {
  const LocalError(this.message);
  final String message;
}

String username(String value) => value.trim().toLowerCase();

String? usernameError(String user) =>
    RegExp(r'^[a-z0-9_]{3,24}$').hasMatch(user)
    ? null
    : 'Username must be 3–24 characters using A–Z, 0–9 or _. No spaces.';

String? passwordError(String password) {
  if (password.length > 128) return 'Password must be 128 characters or fewer.';
  if (password.trim().length < 12) {
    return 'Password needs at least 12 characters, excluding spaces at the ends.';
  }
  return null;
}

class LocalStore {
  static const storage = FlutterSecureStorage();
  static final _random = Random.secure();
  static List<int> _bytes() => List.generate(16, (_) => _random.nextInt(256));
  static final _argon = Argon2id(
    parallelism: 1,
    memory: 19456,
    iterations: 2,
    hashLength: 32,
  );

  static Future<List<int>> _hash(String password, String salt) async {
    final key = await _argon.deriveKey(
      secretKey: SecretKey(utf8.encode(password)),
      nonce: base64Decode(salt),
    );
    return key.extractBytes();
  }

  static bool _matches(List<int> actual, String expected) =>
      Mac(actual) == Mac(base64Decode(expected));

  Future<Map<String, dynamic>?> _read(String key) async {
    final value = await storage.read(key: key);
    return value == null ? null : jsonDecode(value) as Map<String, dynamic>;
  }

  Future<void> _write(String key, Object value) =>
      storage.write(key: key, value: jsonEncode(value));

  Future<void> login(String user, String password) async {
    final account = await _read('account.$user');
    if (account == null ||
        !_matches(
          await _hash(password, account['salt']),
          account['verifier'],
        )) {
      throw const LocalError('Check your username and password.');
    }
  }

  Future<String> create(
    String user,
    String password, {
    String? recovery,
  }) async {
    final invalid = usernameError(user) ?? passwordError(password);
    if (invalid != null) throw LocalError(invalid);
    final key = 'account.$user';
    final account = await _read(key);
    if (recovery == null) {
      if (account != null) {
        throw const LocalError(
          'That username is already taken on this device.',
        );
      }
    } else if (account == null ||
        !_matches(
          (await Sha256().hash(utf8.encode(recovery.trim()))).bytes,
          account['recovery'],
        )) {
      throw const LocalError('Check your username and recovery code.');
    }
    final salt = base64Encode(_bytes());
    final code = base64UrlEncode(_bytes()).replaceAll('=', '');
    await _write(key, {
      'salt': salt,
      'verifier': base64Encode(await _hash(password, salt)),
      'recovery': base64Encode((await Sha256().hash(utf8.encode(code))).bytes),
    });
    return code;
  }

  Future<bool> visible(String user) async =>
      await storage.read(key: 'visible.$user') == 'yes';
  Future<void> discover(String user, bool on) =>
      storage.write(key: 'visible.$user', value: on ? 'yes' : 'no');

  String _pair(String user, String peer) => ([user, peer]..sort()).join('.');
  Future<Map<String, String>> contacts(String user) async {
    final all = await _read('links') ?? {};
    final contacts = <String, String>{};
    for (final entry in all.entries) {
      final parts = entry.key.split('.');
      if (parts.length != 2 || !parts.contains(user)) {
        continue;
      }
      final peer = parts[0] == user ? parts[1] : parts[0];
      contacts[peer] = switch (entry.value) {
        'accepted' => 'accepted',
        'blocked' => 'blocked',
        _ => entry.value == 'from:$user' ? 'sent' : 'received',
      };
    }
    return contacts;
  }

  Future<void> change(String user, String peer, String action) async {
    if (peer == user || usernameError(peer) != null) {
      throw const LocalError('Enter another local username.');
    }
    final key = _pair(user, peer);
    final links = await _read('links') ?? {};
    final current = links[key];
    if (action == 'invite' &&
        current == null &&
        await visible(peer) &&
        await storage.containsKey(key: 'account.$peer')) {
      links[key] = 'from:$user';
    } else if (action == 'accept' && current == 'from:$peer') {
      links[key] = 'accepted';
    } else if (action == 'decline' && current == 'from:$peer') {
      links.remove(key);
    } else if (action == 'block' && current != null) {
      links[key] = 'blocked';
    } else {
      throw const LocalError(
        'Invitation unavailable. Check the username and discovery setting.',
      );
    }
    await _write('links', links);
  }

  // One local, device-protected record per pair. No network delivery.
  Future<List<Map<String, dynamic>>> history(String user, String peer) async {
    final id = _pair(user, peer);
    if ((await _read('links'))?[id] != 'accepted') {
      throw const LocalError('This chat is unavailable.');
    }
    final value = await storage.read(key: 'messages.$id');
    return value == null
        ? []
        : (jsonDecode(value) as List).cast<Map<String, dynamic>>();
  }

  Future<void> send(String user, String peer, String text) async {
    if (text.trim().isEmpty || text.length > 2000) {
      throw const LocalError('Use 1–2,000 characters.');
    }
    final messages = await history(user, peer);
    messages.add({
      'from': user,
      'text': text,
      'time': DateTime.now().toUtc().toIso8601String(),
    });
    await _write('messages.${_pair(user, peer)}', messages);
  }
}
