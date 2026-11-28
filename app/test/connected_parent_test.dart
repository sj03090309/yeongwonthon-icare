import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icare_home/features/parent_home/community_connection.dart';
import 'package:icare_home/features/parent_home/connected_parent.dart';
import 'package:icare_home/features/parent_home/parent_data.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('usage goal is saved as a goal, not an enforced restriction', (
    tester,
  ) async {
    var saved = false;
    final connection = CommunityConnection(
      'https://example.test',
      client: MockClient((request) async {
        final Object payload;
        if (request.url.path == '/v1/sessions/demo') {
          payload = {
            'token': 'test',
            'user': {'id': 'parent'},
          };
        } else if (request.url.path == '/v1/me') {
          payload = {
            'role': 'parent',
            'children': [
              {'id': 'child'},
            ],
          };
        } else if (request.url.path.endsWith('/latest')) {
          payload = {'status': 'empty'};
        } else if (request.url.path.endsWith('/usage')) {
          payload = {'usage': []};
        } else if (request.method == 'PUT') {
          saved = true;
          payload = {
            'appKey': null,
            'dailyLimitMs': 3600000,
            'enforced': false,
          };
        } else {
          payload = {
            'goals': saved
                ? [
                    {
                      'appKey': null,
                      'dailyLimitMs': 3600000,
                      'enforced': false,
                    },
                  ]
                : [],
          };
        }
        return http.Response.bytes(utf8.encode(jsonEncode(payload)), 200);
      }),
    );
    addTearDown(connection.dispose);
    await connection.signIn('test');
    final data = ParentData(connection);
    addTearDown(data.dispose);
    await data.refresh();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ConnectedParent(data: data, analysis: true, openAccount: () {}),
        ),
      ),
    );
    await tester.tap(find.text('사용 목표'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '60');
    await tester.tap(find.text('목표 저장'));
    await tester.pumpAndSettle();
    expect(find.textContaining('자동으로 제한하지 않'), findsOneWidget);
    expect(data.goals.single['enforced'], false);
  });

  testWidgets('shows observed report and usage without inventing actions', (
    tester,
  ) async {
    final connection = CommunityConnection(
      'https://example.test',
      client: MockClient((request) async {
        final payload = switch (request.url.path) {
          '/v1/sessions/demo' => {
            'token': 'test',
            'user': {'id': 'parent'},
          },
          '/v1/me' => {
            'role': 'parent',
            'children': [
              {'id': 'child'},
            ],
          },
          '/v1/children/child/reports/latest' => {
            'status': 'ready',
            'source': 'live',
            'generatedAt': '2026-11-29T00:00:00Z',
            'stale': true,
            'refreshStatus': 'pending',
            'interests': [
              {
                'keyword': '관찰된 게임',
                'description': '관찰된 이용',
                'evidenceIds': ['one'],
              },
            ],
            'actions': [],
            'situation': {'message': '비교할 기록을 모아요'},
          },
          _ => {
            'usage': [
              {
                'id': 'one',
                'localDate': '2026-11-29',
                'appKey': '관찰된 게임',
                'durationMs': 5400000,
              },
            ],
          },
        };
        return http.Response.bytes(utf8.encode(jsonEncode(payload)), 200);
      }),
    );
    addTearDown(connection.dispose);
    await connection.signIn('test');
    final data = ParentData(connection);
    addTearDown(data.dispose);
    await data.refresh();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ConnectedParent(
            data: data,
            analysis: false,
            openAccount: () {},
          ),
        ),
      ),
    );
    expect(find.text('관찰된 게임'), findsOneWidget);
    expect(find.textContaining('이전 리포트'), findsOneWidget);
    expect(find.text('오늘 건넬 질문'), findsNothing);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ConnectedParent(data: data, analysis: true, openAccount: () {}),
        ),
      ),
    );
    expect(find.textContaining('90분'), findsOneWidget);
  });
}
