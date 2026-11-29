import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icare_home/features/parent_home/community_connection.dart';
import 'package:icare_home/features/parent_home/family_insights.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('분석 화면에서 주간·월간 리포트를 열고 관측 부족을 구분한다', (tester) async {
    tester.view.physicalSize = const Size(430, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final requests = <Uri>[];
    var denied = false;
    var showTrend = false;
    var plan = 'basic';
    Map<String, Object?> subscription() => {
      'planId': plan,
      'monthlyPriceKrw': {'basic': 0, 'blue': 9900, 'gold': 19900}[plan],
      'billingMode': 'simulated',
      'status': 'active',
      'availableBenefits': [
        'weekly_report',
        'monthly_report',
        'multi_child_analysis',
      ],
      'entitlements': {
        'weeklyReport': plan != 'basic',
        'monthlyReport': plan == 'gold',
        'multiChildAnalysis': plan == 'gold',
      },
    };
    final api = CommunityConnection(
      'http://localhost',
      client: MockClient((r) async {
        requests.add(r.url);
        if (denied && r.url.path.endsWith('/reports/extended')) {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'error': {'code': 'FORBIDDEN'},
              }),
            ),
            403,
            headers: {'content-type': 'application/json'},
          );
        }
        final Object body;
        switch (r.url.path) {
          case '/v1/sessions/demo':
            body = {
              'token': 'test',
              'user': {'id': 'parent'},
            };
          case '/v1/me':
            body = {
              'id': 'parent',
              'subscription': subscription(),
              'children': [
                {'id': 'child', 'displayName': '하늘'},
                {'id': 'child2', 'displayName': '바다'},
              ],
            };
          case '/v1/me/subscription':
            body = subscription();
          case '/v1/children/child/usage':
            body = {'source': 'live', 'usage': []};
          case '/v1/children/child/reports/extended':
            final weekly = r.url.queryParameters['period'] == 'weekly';
            body = {
              'source': 'live',
              'kind': weekly ? 'weekly' : 'monthly',
              'period': {'from': '2026-11-01', 'to': '2026-11-29'},
              'coverage': {
                'observedDays': weekly ? 2 : 0,
                'expectedDays': weekly ? 7 : 30,
                'quality': 'partial',
              },
              'observedDurationMs': weekly ? 3600000 : 0,
              'topics': weekly
                  ? [
                      {
                        'keyword': '학습',
                        'category': 'education',
                        'durationMs': 3600000,
                        'days': 2,
                        'evidenceIds': ['u1'],
                      },
                    ]
                  : [],
              'comparison': showTrend
                  ? {
                      'previousFrom': '2026-10-25',
                      'previousTo': '2026-10-31',
                      'previousDurationMs': 1800000,
                      'durationDifferenceMs': 1800000,
                      'topicChanges': [
                        {
                          'keyword': '학습',
                          'category': '교육',
                          'currentDurationMs': 3600000,
                          'previousDurationMs': 1800000,
                          'durationDifferenceMs': 1800000,
                        },
                      ],
                    }
                  : null,
              'limits': ['부분 관측'],
              'recommendations': weekly
                  ? [
                      {
                        'message': '무엇을 배우는 게 재미있었어?',
                        'evidenceIds': ['u1'],
                      },
                      {
                        'kind': 'activity',
                        'message': '함께 그림을 그려요.',
                        'evidenceIds': ['u1'],
                      },
                      {
                        'kind': 'explore',
                        'message': '관련 그림책을 살펴봐요.',
                        'evidenceIds': ['u1'],
                      },
                    ]
                  : [],
              'recommendationMode': 'rule_based',
            };
          case '/v1/reports/multi-child':
            body = {
              'source': 'live',
              'kind': 'weekly',
              'period': {'from': '2026-11-01', 'to': '2026-11-07'},
              'children': [
                {
                  'childId': 'child',
                  'observedDurationMs': 60000,
                  'coverage': {
                    'observedDays': 1,
                    'expectedDays': 7,
                    'quality': 'partial',
                  },
                  'topics': [],
                },
                {
                  'childId': 'child2',
                  'observedDurationMs': 0,
                  'coverage': {
                    'observedDays': 0,
                    'expectedDays': 7,
                    'quality': 'unavailable',
                  },
                  'topics': [],
                },
              ],
              'sharedCategories': ['학습'],
              'limits': ['관측된 기록만 표시합니다.'],
            };
          default:
            fail('예상하지 않은 요청 ${r.url}');
        }
        return http.Response.bytes(
          utf8.encode(jsonEncode(body)),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(api.dispose);
    await api.signIn('code');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FamilyInsights(
            connection: api,
            supportId: api.supportId,
            analysis: true,
            visible: true,
            childId: 'child',
            selectChild: (_) {},
            openAccount: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextButton>(
            find.widgetWithText(TextButton, '주간 리포트 · BLUE 이상'),
          )
          .onPressed,
      isNull,
    );
    plan = 'blue';
    await api.billing!.refreshSubscription();
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextButton, '주간 리포트'), findsOneWidget);
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, '월간 리포트 · GOLD'))
          .onPressed,
      isNull,
    );
    plan = 'gold';
    await api.billing!.refreshSubscription();
    await tester.pumpAndSettle();
    await tester.tap(find.text('주간 리포트'));
    await tester.pumpAndSettle();
    expect(find.text('학습'), findsOneWidget);
    expect(find.text('무엇을 배우는 게 재미있었어?'), findsOneWidget);
    expect(find.text('함께할 활동'), findsOneWidget);
    expect(find.text('더 알아보기'), findsOneWidget);
    expect(find.textContaining('규칙 기반 추천'), findsOneWidget);
    expect(find.textContaining('2일 / 7일'), findsOneWidget);
    expect(find.textContaining('비교할 기록이 부족'), findsOneWidget);
    expect(find.textContaining('부분 관측'), findsWidgets);
    expect(requests.last.queryParameters['source'], 'live');
    expect(requests.last.queryParameters['period'], 'weekly');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('월간 리포트'));
    await tester.pumpAndSettle();
    expect(find.textContaining('관측된 기록이 없어요'), findsOneWidget);
    expect(find.text('0분'), findsNothing);
    expect(requests.last.queryParameters['period'], 'monthly');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('다자녀 심층 분석'));
    await tester.pumpAndSettle();
    expect(find.text('하늘'), findsOneWidget);
    expect(find.text('바다'), findsOneWidget);
    expect(find.textContaining('공통 분야: 학습'), findsOneWidget);
    expect(find.text('관측된 기록 없음'), findsOneWidget);
    expect(requests.last.path, '/v1/reports/multi-child');
    await tester.pageBack();
    await tester.pumpAndSettle();
    denied = true;
    await tester.tap(find.text('주간 리포트'));
    await tester.pumpAndSettle();
    expect(find.textContaining('리포트를 불러오지 못했어요'), findsOneWidget);
    expect(find.textContaining('BLUE 이상 이용권'), findsOneWidget);
    denied = false;
    showTrend = true;
    await tester.tap(find.text('다시 확인'));
    await tester.pumpAndSettle();
    expect(find.text('학습'), findsOneWidget);
    expect(find.textContaining('학습 · 이전 기간 대비'), findsOneWidget);
  });
}
