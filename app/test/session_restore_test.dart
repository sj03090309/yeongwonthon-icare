import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icare_home/features/parent_home/community_connection.dart';
import 'package:icare_home/features/parent_home/session_store.dart';

class MemorySessionStore implements SessionStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String data) async {
    value = data;
  }

  @override
  Future<void> clear() async {
    value = null;
  }
}

void main() {
  test(
    'restores a saved parent session after verifying it with the server',
    () async {
      final storage = MemorySessionStore();
      final client = MockClient((request) async {
        if (request.url.path == '/v1/sessions/demo') {
          return http.Response(
            jsonEncode({
              'token': 'saved-token',
              'user': {'id': 'parent'},
            }),
            200,
          );
        }
        expect(request.headers['authorization'], 'Bearer saved-token');
        return http.Response(
          jsonEncode({'id': 'parent', 'role': 'parent', 'children': []}),
          200,
        );
      });
      final first = CommunityConnection(
        'https://example.test',
        client: client,
        sessionStore: storage,
      );
      await first.signIn('test');
      expect(storage.value, isNotNull);
      final second = CommunityConnection(
        'https://example.test',
        client: client,
        sessionStore: storage,
      );
      await second.restore();
      expect(second.supportId, 'parent');
      second.dispose();
    },
  );
  test(
    'deletes an expired token while preserving the device account',
    () async {
      final device = 'ab' * 32;
      final storage = MemorySessionStore()
        ..value = jsonEncode({'token': 'expired', 'device': device});
      final connection = CommunityConnection(
        'https://example.test',
        sessionStore: storage,
        client: MockClient((request) async => http.Response('{}', 401)),
      );
      addTearDown(connection.dispose);
      await connection.restore();
      expect(connection.supportId, isNull);
      final saved = jsonDecode(storage.value!) as Map<String, dynamic>;
      expect(saved['token'], isNull);
      expect(saved['device'], device);
    },
  );
}
