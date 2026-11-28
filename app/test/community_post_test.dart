import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icare_home/features/billing/billing_page.dart';
import 'package:icare_home/features/parent_home/community_connection.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('API 글 전체 화면에서 본문과 댓글을 읽고 새로고침한 다음 목록으로 돌아간다', (tester) async {
    var detailReads = 0;
    var listReads = 0;
    final detailRefresh = Completer<void>();
    final listRefresh = Completer<void>();
    Finder articleText(String text) => find.byWidgetPredicate(
      (widget) => widget is Text && widget.semanticsLabel == text,
    );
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
          if (listReads == 2) await listRefresh.future;
          payload = {
            'posts': [
              {
                'id': '42',
                'title': '긴 산책',
                'authorAlias': '보호자',
                'authorBadge': 'blue',
              },
              {'id': '43', 'title': '다음 글', 'authorAlias': '작성자'},
              {
                'id': '44',
                'title': '다른 글',
                'authorAlias': '다른 작성자',
                'authorBadge': 'basic',
              },
            ],
          };
        case '/v1/posts/42':
          detailReads++;
          if (detailReads == 2) await detailRefresh.future;
          payload = {
            'title': '긴 산책',
            'authorAlias': '보호자',
            'authorBadge': 'gold',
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
    expect(find.byType(BillingPlanBadge), findsOneWidget);
    expect(tester.widget<Text>(find.text('BLUE')).semanticsLabel, 'BLUE 구독 등급');
    expect(find.text('보호자'), findsOneWidget);
    expect(find.text('작성자'), findsOneWidget);
    await tester.tap(find.text('긴 산책'));
    await tester.pumpAndSettle();
    expect(
      ModalRoute.of(tester.element(find.text('긴 산책'))),
      isA<PageRoute<void>>(),
    );
    expect(articleText('공원에서 같이 걸었어요. 1'), findsOneWidget);
    expect(find.byType(BillingPlanBadge), findsOneWidget);
    expect(find.text('GOLD'), findsOneWidget);
    expect(find.text('보호자'), findsOneWidget);
    expect(articleText('우리도 가 봤어요.'), findsOneWidget);
    expect(find.text('댓글'), findsOneWidget);
    for (final (menu, action) in [('게시글 더보기', '글 신고'), ('댓글 더보기', '댓글 신고')]) {
      await tester.tap(find.byTooltip(menu));
      await tester.pumpAndSettle();
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      expect(find.text('커뮤니티 신고'), findsOneWidget);
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byTooltip('게시글 더보기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('새로고침'));
    await tester.pumpAndSettle();
    expect(articleText('공원에서 같이 걸었어요. 1'), findsOneWidget);
    detailRefresh.complete();
    await tester.pumpAndSettle();
    expect(articleText('공원에서 같이 걸었어요. 2'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('커뮤니티'), findsOneWidget);
    expect(find.text('긴 산책'), findsOneWidget);
    expect(listReads, 2);
    listRefresh.complete();
    await tester.pumpAndSettle();
  });
}
