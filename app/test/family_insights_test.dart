import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icare_home/features/parent_home/community_connection.dart';
import 'package:icare_home/features/parent_home/family_insights.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('가족 선택과 동의 변경을 반영하고 live 기록만 읽는다', (tester) async {
    var linked = false, consent = true;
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
            };
          case '/v1/children/b/usage':
            if (consent) {
              data = {
                'source': 'live',
                'usage': [
                  {
                    'localDate': '2026-11-29',
                    'appKey': '읽기',
                    'durationMs': 84000,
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
    expect(find.textContaining('어떤 점이 재미있었어?'), findsOneWidget);
    await tester.tap(find.text('서버 관심사'));
    await tester.pumpAndSettle();
    expect(find.text('최근에 받은 관측 기록'), findsOneWidget);
    expect(find.textContaining('어떤 점이 재미있었어?'), findsOneWidget);
    await tester.pumpWidget(screen(true));
    await tester.pumpAndSettle();
    expect(find.text('1분 24초'), findsOneWidget);
    final usage = reads.last;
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
    await tester.tap(find.byTooltip('새로고침'));
    await tester.pumpAndSettle();
    expect(find.textContaining('공유에 동의해야'), findsOneWidget);
    expect(find.text('1분 24초'), findsNothing);
  });
}
