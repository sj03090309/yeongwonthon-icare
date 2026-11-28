import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icare_home/features/parent_home/community_connection.dart';
import 'package:icare_home/features/parent_home/family_insights.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('선택한 자녀의 사용 목표를 읽고 제한 없이 저장한다', (tester) async {
    final calls = <http.Request>[];
    final api = CommunityConnection(
      'http://localhost',
      client: MockClient((r) async {
        calls.add(r);
        Object data;
        switch (r.url.path) {
          case '/v1/sessions/demo':
            data = {
              'token': 'token',
              'user': {'id': 'parent'},
            };
          case '/v1/me':
            data = {
              'id': 'parent',
              'children': [
                {'id': 'child'},
              ],
            };
          case '/v1/children/child/usage':
            data = {'source': 'live', 'usage': []};
          case '/v1/children/child/usage-goals':
            if (r.method == 'PUT') {
              expect(jsonDecode(r.body)['dailyLimitMs'], 5400000);
              data = {'enforced': false};
            } else {
              data = {
                'goals': [
                  {'appKey': null, 'dailyLimitMs': 3600000, 'enforced': false},
                ],
              };
            }
          default:
            fail('예상하지 않은 요청 ${r.url}');
        }
        return http.Response(jsonEncode(data), 200);
      }),
    );
    addTearDown(api.dispose);
    await api.signIn('test');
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
    await tester.tap(find.text('사용 목표'));
    await tester.pumpAndSettle();
    expect(find.text('60'), findsOneWidget);
    expect(find.textContaining('자동으로 제한하지'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '1441');
    await tester.tap(find.text('목표 저장'));
    await tester.pumpAndSettle();
    expect(find.text('0분부터 1440분까지 입력해 주세요.'), findsOneWidget);
    expect(calls.where((r) => r.method == 'PUT'), isEmpty);
    await tester.enterText(find.byType(TextField), '90');
    await tester.tap(find.text('목표 저장'));
    await tester.pumpAndSettle();
    expect(find.textContaining('목표를 저장했어요'), findsOneWidget);
    expect(calls.where((r) => r.method == 'PUT').length, 1);
  });
}
