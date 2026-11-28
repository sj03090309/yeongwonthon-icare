import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icare_home/features/parent_home/community_connection.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('parent can create a family and display an invite', (
    tester,
  ) async {
    final calls = <String>[];
    final connection = CommunityConnection(
      'https://example.test',
      client: MockClient((request) async {
        calls.add('${request.method} ${request.url.path}');
        final Object payload = switch (request.url.path) {
          '/v1/sessions/demo' => {
            'token': 'test',
            'user': {'id': 'parent'},
          },
          '/v1/me' => {'family': null},
          '/v1/families' => {'familyId': 'family'},
          '/v1/families/family/invites' => {'code': 'ABC123', 'expiresAt': '2026-11-29T12:00:00Z'},
          _ => throw StateError('unexpected path ${request.url}'),
        };
        return http.Response(jsonEncode(payload), 200);
      }),
    );
    addTearDown(connection.dispose);
    await connection.signIn('test');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ParentAccount(connection: connection)),
      ),
    );
    await tester.tap(find.text('자녀 연결 코드 발급'));
    await tester.pumpAndSettle();
    expect(find.text('ABC123'), findsOneWidget);
    expect(calls, contains('POST /v1/families/family/invites'));
  });
}
