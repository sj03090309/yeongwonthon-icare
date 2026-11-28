import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class SessionStore {
  Future<String?> read();
  Future<void> write(String data);
  Future<void> clear();
}

class SecureSessionStore implements SessionStore {
  SecureSessionStore(String baseUrl)
    : _key = 'icare_session_${sha256.convert(utf8.encode(baseUrl))}';
  final String _key;
  final _storage = const FlutterSecureStorage();

  @override
  Future<String?> read() => _storage.read(key: _key);
  @override
  Future<void> write(String data) => _storage.write(key: _key, value: data);
  @override
  Future<void> clear() => _storage.delete(key: _key);
}
