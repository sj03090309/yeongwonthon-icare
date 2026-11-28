import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icare_home/features/parent_home/community_connection.dart';
import 'package:icare_home/features/parent_home/request_failure.dart';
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

class FailingSessionStore implements SessionStore {
  @override
  Future<String?> read() async => null;
  @override
  Future<void> write(String data) async => throw StateError('storage failed');
  @override
  Future<void> clear() async {}
}

void main() {
  test('retries a stored session after an offline startup', () async {
    final storage = MemorySessionStore()
      ..value = jsonEncode({'token': 'saved-token', 'id': 'parent'});
    final recovery = Completer<http.Response>();
    var requests = 0;
    final connection = CommunityConnection(
      'https://example.test',
      sessionStore: storage,
      client: MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer saved-token');
        if (++requests == 1) throw http.ClientException('offline');
        return recovery.future;
      }),
    );
    addTearDown(connection.dispose);
    await connection.restore();
    expect(connection.restoreFailure?.kind, RecoveryKind.connection);
    expect(connection.supportId, isNull);
    expect(storage.value, contains('saved-token'));

    final first = connection.retryRestore();
    final second = connection.retryRestore();
    expect(first, same(second));
    expect(connection.restoreFailure?.kind, RecoveryKind.connection);
    recovery.complete(
      http.Response(jsonEncode({'id': 'parent', 'role': 'parent'}), 200),
    );
    await first;
    expect(requests, 2);
    expect(connection.supportId, 'parent');
    expect(connection.restoreFailure, isNull);
  });

  test('a restore retry shares an in-progress explicit sign-in', () async {
    final storage = MemorySessionStore()
      ..value = jsonEncode({'token': 'saved-token', 'id': 'saved-parent'});
    final signInStarted = Completer<void>();
    final signInResponse = Completer<http.Response>();
    var reads = 0;
    final connection = CommunityConnection(
      'https://example.test',
      sessionStore: storage,
      client: MockClient((request) async {
        if (request.url.path.endsWith('/sessions/demo')) {
          signInStarted.complete();
          return signInResponse.future;
        }
        if (++reads == 1) return http.Response('{}', 503);
        expect(request.headers['authorization'], 'Bearer new-token');
        return http.Response(
          jsonEncode({'id': 'new-parent', 'role': 'parent'}),
          200,
        );
      }),
    );
    addTearDown(connection.dispose);
    await connection.restore();
    final signIn = connection.signIn('test');
    await signInStarted.future;
    final retry = connection.retryRestore();
    signInResponse.complete(
      http.Response(
        jsonEncode({
          'token': 'new-token',
          'user': {'id': 'new-parent'},
        }),
        200,
      ),
    );
    await Future.wait([signIn, retry]);

    expect(reads, 1);
    expect(connection.supportId, 'new-parent');
    expect(connection.restoreFailure, isNull);
    expect((await connection.get('me'))['id'], 'new-parent');
  });

  test('rejects a child session when restoring a parent account', () async {
    final storage = MemorySessionStore()
      ..value = jsonEncode({'token': 'child-token'});
    final connection = CommunityConnection(
      'https://example.test',
      sessionStore: storage,
      client: MockClient(
        (_) async =>
            http.Response(jsonEncode({'id': 'child', 'role': 'child'}), 200),
      ),
    );
    addTearDown(connection.dispose);
    await connection.restore();
    expect(connection.supportId, isNull);
  });
  test(
    'failed session storage does not leave a partially signed-in account',
    () async {
      final connection = CommunityConnection(
        'https://example.test',
        sessionStore: FailingSessionStore(),
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'token': 'token',
              'user': {'id': 'parent'},
            }),
            200,
          ),
        ),
      );
      addTearDown(connection.dispose);
      await expectLater(connection.signIn('test'), throwsStateError);
      expect(connection.supportId, isNull);
    },
  );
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
