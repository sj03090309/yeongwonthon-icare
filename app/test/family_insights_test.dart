import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icare_home/features/parent_home/community_connection.dart';
import 'package:icare_home/features/parent_home/family_insights.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('가족 선택과 동의 변경을 반영하고 live 기록만 읽는다', (tester) async {
    tester.view.physicalSize = const Size(430, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var linked = false, consent = true;
    Completer<void>? usageResponse;
    final reads = <Uri>[];
    final api = CommunityConnection(
      'http://localhost',
      client: MockClient((r) async {
        reads.add(r.url);
        int status = 200;
        final Object data;
        switch (r.url.path) {
          case '/v1/sessions/demo':
            data = {
              'token': 'test',
              'user': {'id': 'parent'},
            };
          case '/v1/me':
            data = {
              'id': 'parent',
              'children': [
                if (linked) ...[
                  {'id': 'a', 'displayName': ''},
                  {'id': 'b', 'displayName': '하늘'},
                ],
              ],
            };
          case '/v1/children/a/reports/latest':
            data = {'status': 'empty', 'source': 'live'};
          case '/v1/children/b/reports/latest':
            data = {
              'status': 'ready',
              'source': 'live',
              'interests': [
                {'keyword': '서버 관심사', 'description': '최근에 받은 관측 기록'},
              ],
              'actions': [
                {'kind': 'conversation', 'title': '어떤 점이 재미있었어?'},
              ],
              'situation': {
                'kind': 'insufficient_baseline',
                'message': '이전 기록이 아직 부족해요.',
              },
            };
          case '/v1/children/b/reports/extended':
            data = {
              'source': 'live',
              'period': {'from': '2026-11-23', 'to': '2026-11-29'},
              'coverage': {
                'observedDays': 1,
                'expectedDays': 7,
                'quality': 'partial',
              },
              'observedDurationMs': 60000,
              'topics': [
                {
                  'keyword': '서버 관심사',
                  'durationMs': 60000,
                  'days': 1,
                  'sessionCount': 1,
                  'daily': [],
                  'apps': [],
                },
              ],
              'limits': <String>[],
            };
          case '/v1/children/b/usage':
            await usageResponse?.future;
            if (consent) {
              data = {
                'source': 'live',
                'usage': [
                  {
                    'localDate': r.url.queryParameters['to'],
                    'appKey': 'reading-key', 'appName': '읽기',
                    'durationMs': 84000,
                  },
                  {
                    'localDate': r.url.queryParameters['to'],
                    'appKey': 'unobserved-key', 'appName': '관측되지 않은 시간',
                    'durationMs': null,
                  },
                  {
                    'localDate': r.url.queryParameters['from'],
                    'category': '학습',
                    'durationMs': 0,
                  },
                  {
                    'localDate': DateTime.parse(r.url.queryParameters['to']!)
                        .subtract(const Duration(days: 2))
                        .toIso8601String()
                        .substring(0, 10),
                    'appKey': 'unknown-key', 'appName': '시간 미확인 앱',
                    'durationMs': null,
                  },
                ],
              };
            } else {
              status = 403;
              data = {
                'error': {'code': 'CONSENT_REQUIRED'},
              };
            }
          default:
            fail('예상하지 않은 요청 ${r.url}');
        }
        return http.Response.bytes(
          utf8.encode(jsonEncode(data)),
          status,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(api.dispose);
    await api.signIn('code');
    String? selected;
    Widget screen(bool analysis) => MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => FamilyInsights(
            key: ValueKey(analysis),
            connection: api,
            supportId: api.supportId,
            visible: true,
            analysis: analysis,
            childId: selected,
            selectChild: (id) => setState(() => selected = id),
            openAccount: () {},
          ),
        ),
      ),
    );
    await tester.pumpWidget(screen(false));
    await tester.pumpAndSettle();
    expect(find.text('아직 연결된 자녀가 없어요.'), findsOneWidget);
    expect(reads.any((u) => u.path.contains('/children/')), isFalse);
    linked = true;
    await tester.tap(find.byTooltip('새로고침'));
    await tester.pumpAndSettle();
    expect(find.text('아직 도착한 리포트가 없어요.'), findsOneWidget);
    expect(find.text('자녀 · a'), findsOneWidget);
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    expect(find.text('자녀 · a'), findsWidgets);
    await tester.tap(find.text('하늘').last);
    await tester.pumpAndSettle();
    expect(find.text('하늘'), findsOneWidget);
    expect(find.text('서버 관심사'), findsOneWidget);
    final conversation = find.byWidgetPredicate(
      (widget) => widget is Text && widget.semanticsLabel == '어떤 점이 재미있었어?',
    );
    expect(conversation, findsOneWidget);
    await tester.tap(find.text('서버 관심사'));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Text && widget.semanticsLabel == '최근에 받은 관측 기록',
      ),
      findsOneWidget,
    );
    expect(conversation, findsOneWidget);
    expect(find.text('기록에서 확인한 내용'), findsNothing);
    await tester.tap(find.text('상세 관심사 보기'));
    await tester.pumpAndSettle();
    expect(find.text('상세 관심사 · 서버 관심사'), findsOneWidget);
    expect(find.text('관측 세션 1회'), findsOneWidget);
    expect(reads.last.path, '/v1/children/b/reports/extended');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('리포트의 관측 범위'));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Text && widget.semanticsLabel == '이전 기록이 아직 부족해요.',
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(screen(true));
    await tester.pumpAndSettle();
    expect(find.text('1분 24초'), findsOneWidget);
    expect(find.textContaining('기록 3일'), findsOneWidget);
    expect(find.text('기록일 평균'), findsOneWidget);
    expect(find.text('42초'), findsOneWidget);
    expect(find.text('시간이 확인된 2일 기준'), findsOneWidget);
    expect(find.text('가장 길게 이용한 날'), findsOneWidget);
    expect(find.text('날짜별 기록 보기'), findsOneWidget);
    expect(find.text('읽기'), findsNothing);
    final usage = reads.last;
    await tester.tap(find.text('최근 7일 이용 기록'));
    await tester.pumpAndSettle();
    expect(find.text('날짜별 이용 기록'), findsOneWidget);
    expect(find.text('읽기'), findsOneWidget);
    expect(find.text('1분 24초'), findsOneWidget);
    expect(find.text('시간 미확인'), findsOneWidget);
    final start = DateTime.parse(usage.queryParameters['from']!);
    final startDay = find.byWidgetPredicate(
      (widget) =>
          widget is Semantics &&
          (widget.properties.label?.startsWith(
                '${start.year}년 ${start.month}월 ${start.day}일,',
              ) ??
              false),
    );
    await tester.tap(startDay);
    await tester.pumpAndSettle();
    expect(find.text('기록된 이용시간 0분'), findsOneWidget);
    expect(find.text('학습'), findsOneWidget);
    expect(find.text('읽기'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(usage.path, '/v1/children/b/usage');
    expect(
      DateTime.parse(usage.queryParameters['to']!)
          .difference(DateTime.parse(usage.queryParameters['from']!))
          .inDays,
      6,
    );
    expect(
      reads
          .where((u) => u.path.contains('/children/'))
          .every((u) => u.queryParameters['source'] == 'live'),
      isTrue,
    );
    consent = false;
    final pending = usageResponse = Completer<void>();
    await tester.tap(find.byTooltip('새로고침'));
    await tester.pump();
    expect(find.text('1분 24초'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    pending.complete();
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Text &&
            (widget.semanticsLabel ?? widget.data ?? '').contains('공유에 동의해야'),
      ),
      findsOneWidget,
    );
    expect(find.text('1분 24초'), findsNothing);
  });
}
