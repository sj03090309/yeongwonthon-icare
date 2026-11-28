import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icare_home/features/parent_home/community_connection.dart';

void main() {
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
