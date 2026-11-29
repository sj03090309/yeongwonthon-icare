import 'dart:convert';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icare_home/features/child/family_link_qr.dart';
import 'package:icare_home/features/parent_home/community_connection.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('가족 연결 QR에는 앱의 연결 코드만 담을 수 있다', () {
    const code =
        '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
    expect(decodeFamilyLinkQr(encodeFamilyLinkQr(code)), code);
    expect(decodeFamilyLinkQr(encodeFamilyLinkQr('ABC123')), 'ABC123');
    for (final invalid in [
      null,
      code,
      'https://example.test/$code',
      'icare:family:v2:$code',
      encodeFamilyLinkQr(''),
      encodeFamilyLinkQr('abc\n'),
      encodeFamilyLinkQr('a' * 201),
    ]) {
      expect(decodeFamilyLinkQr(invalid), isNull);
    }
  });

  testWidgets(
    'parent can create a family and display an invite',
    (tester) async {
      final isIOS = defaultTargetPlatform == TargetPlatform.iOS;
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
            '/v1/families/family/invites' => {
              'code': 'ABC123',
              'expiresAt': '2026-11-29T12:00:00Z',
            },
            _ => throw StateError('unexpected path ${request.url}'),
          };
          return http.Response(jsonEncode(payload), 200);
        }),
      );
      addTearDown(connection.dispose);
      await connection.signIn('test');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ParentAccount(connection: connection, openChild: () {}),
          ),
        ),
      );
      expect(find.text('자녀 화면 열기'), isIOS ? findsNothing : findsOneWidget);
      await tester.tap(find.text('자녀 연결 코드 발급'));
      await tester.pumpAndSettle();
      expect(find.text('ABC123'), findsOneWidget);
      expect(find.byType(FamilyLinkQr), isIOS ? findsNothing : findsOneWidget);
      expect(
        find.textContaining(
          isIOS ? '자녀의 Android 기기에서 이 코드를' : '자녀 기기에서 QR을 스캔하거나',
        ),
        findsOneWidget,
      );
      expect(calls, contains('POST /v1/families/family/invites'));
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );
}
