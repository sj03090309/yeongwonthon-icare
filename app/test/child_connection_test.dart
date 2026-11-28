import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icare_home/features/parent_home/community_connection.dart';
import 'package:flutter/services.dart';
import 'package:icare_home/platform/child_collection_control.dart';
import 'package:icare_home/platform/collection_bridge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'family join schedules collection and withdrawal stops locally first',
    () async {
      const channel = MethodChannel('test/child-flow');
      final events = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        events.add(call.method);
        return switch (call.method) {
          'status' => {'enabled': false, 'withdrawalPending': false},
          'enable' => 'epoch',
          'schedule' => true,
          'withdraw' => 'request',
          'sendWithdrawal' => 'RETRY',
          _ => throw StateError('unexpected method'),
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final connection = CommunityConnection(
        'https://example.test',
        role: 'child',
        collectionControl: ChildCollectionControl(
          (child, scope) =>
              CollectionBridge('https://example.test', child, scope: scope, channel: channel),
        ),
        client: MockClient((request) async {
          events.add(request.url.path);
          switch (request.url.path) {
            case '/v1/sessions/demo':
              return http.Response(
                jsonEncode({
                  'token': 'token',
                  'user': {'id': 'child'},
                }),
                200,
              );
            case '/v1/families/join':
              return http.Response(jsonEncode({'familyId': 'family'}), 200);
            case '/v1/me':
              return http.Response(
                jsonEncode({
                  'id': 'child',
                  'role': 'child',
                  'family': {'id': 'family'},
                  'scopes': ['usage'],
                }),
                200,
              );
            default:
              throw StateError('unexpected network request');
          }
        }),
      );
      addTearDown(connection.dispose);
      await connection.signIn('code');
      await connection.joinFamily('invite', usageConsent: true);
      await connection.put('me/consent', {
        'version': 'v1',
        'scopes': ['usage'],
        'enabled': false,
      });
      expect(events, [
        '/v1/sessions/demo',
        '/v1/families/join',
        '/v1/me',
        'status',
        'enable',
        'schedule',
        'withdraw',
        'schedule',
        'sendWithdrawal',
      ]);
    },
  );
  test(
    'child session accepts an invite only with explicit usage consent',
    () async {
      final calls = <String>[];
      final connection = CommunityConnection(
        'https://example.test',
        role: 'child',
        client: MockClient((request) async {
          calls.add(request.url.path);
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          if (request.url.path == '/v1/sessions/demo') {
            expect(body['role'], 'child');
            return http.Response(
              jsonEncode({
                'token': 'child-token',
                'user': {'id': 'child'},
              }),
              200,
            );
          }
          expect(request.headers['authorization'], 'Bearer child-token');
          expect(body['code'], 'ABC123');
          expect(body['scopes'], ['usage']);
          return http.Response(
            jsonEncode({'familyId': 'family', 'membershipStatus': 'active'}),
            200,
          );
        }),
      );
      addTearDown(connection.dispose);
      await connection.signIn('test');
      await connection.joinFamily('ABC123', usageConsent: true);
      expect(calls, ['/v1/sessions/demo', '/v1/families/join']);
    },
  );
}
