import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icare_home/features/child/child_connection_page.dart';
import 'package:icare_home/features/parent_home/community_connection.dart';
import 'package:icare_home/features/parent_home/session_store.dart';
import 'package:material_ui/material_ui.dart';

class SavedSession implements SessionStore {
  @override
  Future<String?> read() async => jsonEncode({'token': 'saved'});
  @override
  Future<void> write(String data) async {}
  @override
  Future<void> clear() async {}
}

void main() {
  testWidgets('restored session can retry a failed family lookup', (
    tester,
  ) async {
    var calls = 0;
    final connection = CommunityConnection(
      'https://example.test',
      role: 'child',
      sessionStore: SavedSession(),
      client: MockClient((request) async {
        calls++;
        if (calls == 2) return http.Response('{}', 503);
        return http.Response(
          jsonEncode({
            'id': 'child',
            'role': 'child',
            'family': {'id': 'family'},
            'scopes': ['usage'],
          }),
          200,
        );
      }),
    );
    addTearDown(connection.dispose);
    await tester.pumpWidget(
      MaterialApp(home: ChildConnectionPage(connection: connection)),
    );
    await tester.pumpAndSettle();
    expect(find.text('가족 상태 다시 확인'), findsOneWidget);
    expect(find.text('가족 연결'), findsNothing);
    await tester.tap(find.text('가족 상태 다시 확인'));
    await tester.pumpAndSettle();
    expect(find.text('가족이 연결되었어요.'), findsOneWidget);
  });
  testWidgets('child joins a family after reviewing the usage consent', (
    tester,
  ) async {
    var joined = false;
    final connection = CommunityConnection(
      'https://example.test',
      role: 'child',
      client: MockClient((request) async {
        if (request.url.path == '/v1/sessions/demo') {
          return http.Response(
            jsonEncode({
              'token': 'child-token',
              'user': {'id': 'child'},
            }),
            200,
          );
        }
        if (request.url.path == '/v1/me') {
          return http.Response(
            jsonEncode({
              'id': 'child',
              'role': 'child',
              'family': joined ? {'id': 'family'} : null,
              'scopes': joined ? ['usage'] : [],
            }),
            200,
          );
        }
        if (request.url.path == '/v1/me/consent') {
          expect(request.method, 'PUT');
          return http.Response(
            jsonEncode({'enabled': jsonDecode(request.body)['enabled']}),
            200,
          );
        }
        expect(jsonDecode(request.body)['scopes'], ['usage']);
        expect(jsonDecode(request.body)['displayName'], '하린');
        joined = true;
        return http.Response(
          jsonEncode({'familyId': 'family', 'membershipStatus': 'active'}),
          200,
        );
      }),
    );
    addTearDown(connection.dispose);
    await tester.pumpWidget(
      MaterialApp(home: ChildConnectionPage(connection: connection)),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'test');
    await tester.tap(find.text('접속'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'ABC123');
    await tester.enterText(find.byType(TextField).last, '하린');
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '가족 연결'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('가족 연결'));
    await tester.pumpAndSettle();
    expect(find.text('가족이 연결되었어요.'), findsOneWidget);
    expect(find.textContaining('자동 수집은 아직 지원하지 않아요'), findsOneWidget);
    await tester.tap(find.text('수집 동의 철회'));
    await tester.pumpAndSettle();
    expect(find.text('수집 동의를 철회했어요.'), findsOneWidget);
    await tester.tap(find.text('수집 동의 다시 설정'));
    await tester.pumpAndSettle();
    expect(find.text('수집 동의 철회'), findsOneWidget);
  });
}
