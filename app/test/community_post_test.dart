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
    var reports = 0;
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
                'tags': ['가족 활동', '산책', '가족 활동'],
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
            'tags': ['가족 활동', '산책', '가족 활동'],
            'body': '공원에서 같이 걸었어요. $detailReads',
            'commentItems': [
              {'id': '5', 'body': '우리도 가 봤어요.'},
            ],
          };
        case '/v1/posts/42/comments/5/reports':
          reports++;
          expect(request.method, 'POST');
          expect(jsonDecode(request.body), {
            'category': 'other',
            'reason': '운영 검토가 필요해요.',
          });
          payload = {'moderationId': '접수-1'};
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
    expect(find.text('가족 활동 · 산책'), findsOneWidget);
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
    expect(find.text('댓글 1'), findsOneWidget);
    expect(find.text('가족 활동 · 산책'), findsOneWidget);
    await tester.tap(find.byTooltip('게시글 더보기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('글 신고'));
    await tester.pumpAndSettle();
    expect(find.text('커뮤니티 신고'), findsOneWidget);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('1번째 댓글 더보기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('댓글 신고'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '운영 검토가 필요해요.');
    await tester.pump();
    await tester.tap(find.text('신고 접수'));
    await tester.pumpAndSettle();
    expect(reports, 1);
    expect(find.textContaining('접수 번호 접수-1'), findsOneWidget);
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

  testWidgets('글 검색과 일시적 갱신 오류는 같은 계정의 목록에서만 동작한다', (tester) async {
    var account = 'parent-a';
    var failRefresh = false;
    var forbidden = false;
    final connection = CommunityConnection(
      'https://example.test',
      client: MockClient((request) async {
        late final Object payload;
        var status = 200;
        switch (request.url.path) {
          case '/v1/sessions/demo':
            payload = {
              'token': account,
              'user': {'id': account},
            };
          case '/v1/posts':
            if (forbidden || failRefresh) {
              status = forbidden ? 403 : 503;
              payload = {'error': {}};
            } else {
              payload = {
                'posts': [
                  {
                    'id': '1',
                    'title': account == 'parent-a' ? '아이와 주말 미술' : '새 계정 글',
                    'authorAlias': '보호자',
                    'tags': ['만들기'],
                  },
                  {'id': '2', 'title': '짧은 산책', 'authorAlias': '글쓴이'},
                ],
              };
            }
          default:
            fail('예상하지 않은 경로 ${request.url.path}');
        }
        return http.Response.bytes(utf8.encode(jsonEncode(payload)), status);
      }),
    );
    addTearDown(connection.dispose);
    await connection.signIn('demo');

    Widget screen() => MaterialApp(
      home: Scaffold(
        body: ConnectedCommunity(
          connection: connection,
          supportId: connection.supportId,
          visible: true,
          openAccount: () {},
        ),
      ),
    );

    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    failRefresh = true;
    await tester.tap(find.byTooltip('새로고침'));
    await tester.pumpAndSettle();
    expect(find.text('아이와 주말 미술'), findsOneWidget);
    expect(find.textContaining('이전 목록'), findsOneWidget);
    failRefresh = false;
    await tester.tap(find.text('다시 불러오기'));
    await tester.pumpAndSettle();
    expect(find.textContaining('이전 목록'), findsNothing);

    await tester.tap(find.byTooltip('글 검색'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '보호자 만들기');
    await tester.pump();
    expect(find.text('아이와 주말 미술'), findsOneWidget);
    expect(find.text('짧은 산책'), findsNothing);
    await tester.enterText(find.byType(TextField), '없는 검색어');
    await tester.pump();
    expect(find.text('검색 결과가 없어요.'), findsOneWidget);
    await tester.tap(find.text('전체 글 보기'));
    await tester.pumpAndSettle();
    expect(find.text('짧은 산책'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '아이와');

    account = 'parent-b';
    await connection.signIn('demo');
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('아이와 주말 미술'), findsNothing);
    expect(find.text('새 계정 글'), findsOneWidget);

    forbidden = true;
    await tester.tap(find.byTooltip('새로고침'));
    await tester.pumpAndSettle();
    expect(find.text('새 계정 글'), findsNothing);
    expect(find.text('다시 불러오기'), findsOneWidget);
  });
}
