import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icare_home/features/parent_home/community_connection.dart';
import 'package:icare_home/features/parent_home/extended_report.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('실제 서버가 생성한 월간 응답을 표시한다', (tester) async {
    tester.view.physicalSize = const Size(500, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final response = File('test/fixtures/extended_report_response.json')
        .readAsBytesSync();
    final api = CommunityConnection(
      'http://localhost',
      client: MockClient(
        (request) async => http.Response.bytes(
          response,
          200,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
    addTearDown(api.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ExtendedReportPage(
          connection: api,
          childId: 'child',
          period: 'monthly',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('게임'), findsOneWidget);
    expect(find.textContaining('시간 확인 1일 기준'), findsOneWidget);
    await tester.tap(find.text('게임'));
    await tester.pumpAndSettle();
    expect(find.text('상세 관심사 · 게임'), findsOneWidget);
    expect(find.text('관측 세션 1회'), findsOneWidget);
  });
  testWidgets('월간 리포트는 날짜와 구간의 관측 상태를 표시한다', (tester) async {
    tester.view.physicalSize = const Size(500, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = CommunityConnection(
      'http://localhost',
      client: MockClient(
        (request) async => http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'source': 'live',
              'period': {'from': '2026-10-31', 'to': '2026-11-29'},
              'coverage': {
                'observedDays': 2,
                'expectedDays': 30,
                'quality': 'partial',
              },
              'observedDurationMs': 0,
              'topics': [],
              'days': [
                {
                  'date': '2026-11-27',
                  'state': 'observed',
                  'durationMs': null,
                  'quality': 'partial',
                },
                {
                  'date': '2026-11-28',
                  'state': 'observed',
                  'durationMs': 0,
                  'quality': 'partial',
                },
                {
                  'date': '2026-11-29',
                  'state': 'unobserved',
                  'durationMs': null,
                  'quality': 'unavailable',
                },
              ],
              'categories': [
                {'category': '학습', 'durationMs': 0},
              ],
              'weeklyBuckets': [
                {
                  'from': '2026-11-23',
                  'to': '2026-11-29',
                  'observedDays': 1,
                  'durationMs': 0,
                  'categories': [
                    {'category': '학습', 'durationMs': 0},
                  ],
                },
              ],
              'limits': <String>[],
            }),
          ),
          200,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
    addTearDown(api.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ExtendedReportPage(
          connection: api,
          childId: 'child',
          period: 'monthly',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('시간 확인 1일 기준'), findsOneWidget);
    await tester.tap(find.text('날짜별 관측 기록'));
    await tester.pumpAndSettle();
    expect(find.text('0분 · 부분 관측'), findsOneWidget);
    expect(find.text('기록 없음'), findsOneWidget);
    expect(find.text('시간 미확인 · 부분 관측'), findsOneWidget);
    await tester.tap(find.text('7일 단위 관측 기록'));
    await tester.pumpAndSettle();
    expect(find.text('2026-11-23 ~ 2026-11-29'), findsOneWidget);
    expect(find.textContaining('학습 0분'), findsOneWidget);
  });

  testWidgets('다자녀 분석에서 가족 활동과 자녀 추가 안내를 표시한다', (tester) async {
    tester.view.physicalSize = const Size(500, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = CommunityConnection(
      'http://localhost',
      client: MockClient(
        (request) async => http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'source': 'live',
              'period': {'from': '2026-11-23', 'to': '2026-11-29'},
              'children': [
                {
                  'childId': 'child',
                  'coverage': {
                    'observedDays': 1,
                    'expectedDays': 7,
                    'quality': 'partial',
                  },
                  'observedDurationMs': 1000,
                  'topics': [],
                },
              ],
              'sharedCategories': <String>[],
              'familyActivities': [
                {'message': '함께 그림을 그려 보세요.'},
              ],
              'limits': <String>[],
            }),
          ),
          200,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
    addTearDown(api.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: MultiChildReportPage(
          connection: api,
          childNames: const {'child': '하늘'},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('함께 그림을 그려 보세요.'), findsOneWidget);
    expect(find.textContaining('자녀를 추가로 연결하면'), findsOneWidget);
  });

  testWidgets('관심사 상세에서 미관측과 관련 앱, 미확정 세션을 구분한다', (tester) async {
    tester.view.physicalSize = const Size(500, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = CommunityConnection(
      'http://localhost',
      client: MockClient(
        (request) async => http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'source': 'live',
              'kind': 'weekly',
              'period': {'from': '2026-11-23', 'to': '2026-11-29'},
              'coverage': {
                'observedDays': 2,
                'expectedDays': 7,
                'quality': 'partial',
              },
              'observedDurationMs': 3600000,
              'topics': [
                {
                  'keyword': '학습',
                  'durationMs': 3600000,
                  'days': 1,
                  'sessionCount': null,
                  'daily': [
                    {
                      'date': '2026-11-23',
                      'durationMs': 3600000,
                      'state': 'observed',
                    },
                    {
                      'date': '2026-11-24',
                      'durationMs': null,
                      'state': 'topic_unobserved',
                    },
                    {
                      'date': '2026-11-25',
                      'durationMs': null,
                      'state': 'unobserved',
                    },
                  ],
                  'apps': [
                    {'name': 'Duolingo', 'durationMs': 3600000},
                  ],
                  'evidenceIds': ['u1'],
                },
              ],
              'limits': <String>[],
            }),
          ),
          200,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
    addTearDown(api.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ExtendedReportPage(
          connection: api,
          childId: 'child',
          period: 'weekly',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('학습'));
    await tester.pumpAndSettle();
    expect(find.text('상세 관심사 · 학습'), findsOneWidget);
    expect(find.textContaining('세션 수 미확정'), findsOneWidget);
    expect(find.textContaining('Duolingo'), findsOneWidget);
    expect(find.textContaining('해당 관심사 관측 없음'), findsOneWidget);
    expect(find.textContaining('기록 없음'), findsOneWidget);
  });
}
