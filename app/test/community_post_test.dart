import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icare_home/features/parent_home/community_connection.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('API 글 전체 화면에서 본문과 댓글을 읽고 새로고침한 다음 목록으로 돌아간다', (tester) async {
    var detailReads = 0;
    var listReads = 0;
    final client = MockClient((request) async {
      final Object payload;
      switch (request.url.path) {
        case '/v1/sessions/demo':
          payload = {
            'token': 'session',
            'user': {'id': 'parent'},
          };
        case '/v1/posts':
          listReads++;
          payload = {
            'posts': [
              {'id': '42', 'title': '긴 산책', 'authorAlias': '보호자'},
            ],
          };
        case '/v1/posts/42':
          detailReads++;
          payload = {
            'title': '긴 산책',
            'authorAlias': '보호자',
            'body': '공원에서 같이 걸었어요. $detailReads',
            'commentItems': [
              {'id': '5', 'body': '우리도 가 봤어요.'},
            ],
          };
        default:
          fail('예상하지 않은 경로 ${request.url.path}');
      }
      return http.Response.bytes(utf8.encode(jsonEncode(payload)), 200);
    });
    final connection = CommunityConnection(
      'https://example.test',
      client: client,
    );
    addTearDown(connection.dispose);
    await connection.signIn('demo');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ConnectedCommunity(
            connection: connection,
            supportId: connection.supportId,
            visible: true,
            openAccount: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('긴 산책'));
    await tester.pumpAndSettle();
    expect(
      ModalRoute.of(tester.element(find.text('긴 산책'))),
      isA<PageRoute<void>>(),
    );
    expect(find.text('공원에서 같이 걸었어요. 1'), findsOneWidget);
    expect(find.text('우리도 가 봤어요.'), findsOneWidget);
    expect(find.text('글 신고'), findsOneWidget);
    expect(find.byTooltip('댓글 신고'), findsOneWidget);
    await tester.tap(find.byTooltip('새로고침'));
    await tester.pumpAndSettle();
    expect(find.text('공원에서 같이 걸었어요. 2'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('커뮤니티'), findsOneWidget);
    expect(listReads, 2);
  });
}
