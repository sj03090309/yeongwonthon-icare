import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icare_home/features/parent_home/community_connection.dart';
import 'package:icare_home/features/parent_home/parent_data.dart';

void main() {
  test(
    'loads the selected child report and usage through the parent session',
    () async {
      final requests = <Uri>[];
      final connection = CommunityConnection(
        'https://example.test',
        client: MockClient((request) async {
          requests.add(request.url);
          final payload = switch (request.url.path) {
            '/v1/sessions/demo' => {
              'token': 'test',
              'user': {'id': 'parent'},
            },
            '/v1/me' => {
              'role': 'parent',
              'children': [
                {'id': 'child', 'displayName': '하린'},
              ],
            },
            '/v1/children/child/reports/latest' => {
              'status': 'ready',
              'source': 'live',
              'period': {'from': '2026-11-01', 'to': '2026-11-07'},
              'interests': [
                {
                  'keyword': 'game',
                  'description': 'observed',
                  'evidenceIds': ['one'],
                },
              ],
              'actions': [],
              'situation': {'message': 'observed'},
            },
            '/v1/children/child/usage' => {
              'source': 'live',
              'usage': [
                {
                  'id': 'one',
                  'localDate': '2026-11-29',
                  'appKey': 'game',
                  'durationMs': 60000,
                },
              ],
            },
            _ => throw StateError('unexpected path ${request.url}'),
          };
          return http.Response.bytes(utf8.encode(jsonEncode(payload)), 200);
        }),
      );
      addTearDown(connection.dispose);
      await connection.signIn('test');
      final data = ParentData(connection, clock: () => DateTime(2026, 11, 29));
      addTearDown(data.dispose);
      await data.refresh();
      expect(data.childId, 'child');
      expect(data.childNames['child'], '하린');
      expect(data.report?['status'], 'ready');
      expect(data.usage.single['durationMs'], 60000);
      expect(requests.last.queryParameters, {
        'source': 'live',
        'from': '2026-11-01',
        'to': '2026-11-07',
      });
    },
  );

  test('clears previously loaded data when consent is revoked', () async {
    var revoked = false;
    final connection = CommunityConnection(
      'https://example.test',
      client: MockClient((request) async {
        if (request.url.path == '/v1/sessions/demo') {
          return http.Response(
            jsonEncode({
              'token': 'test',
              'user': {'id': 'parent'},
            }),
            200,
          );
        }
        if (request.url.path == '/v1/me') {
          return http.Response(
            jsonEncode({
              'role': 'parent',
              'children': [
                {'id': 'child'},
              ],
            }),
            200,
          );
        }
        if (revoked) {
          return http.Response(
            jsonEncode({
              'error': {'code': 'CONSENT_REQUIRED'},
            }),
            403,
          );
        }
        if (request.url.path.endsWith('/latest')) {
          return http.Response(
            jsonEncode({'status': 'ready', 'interests': []}),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'usage': [
              {'id': 'private'},
            ],
          }),
          200,
        );
      }),
    );
    addTearDown(connection.dispose);
    await connection.signIn('test');
    final data = ParentData(connection);
    addTearDown(data.dispose);
    await data.refresh();
    expect(data.usage, isNotEmpty);
    revoked = true;
    await data.refresh();
    expect(data.report, isNull);
    expect(data.usage, isEmpty);
    expect(data.error.toString(), contains('동의'));
  });

  test('keeps synthetic data separate from live requests', () async {
    final sources = <String?>[];
    final connection = CommunityConnection(
      'https://example.test',
      client: MockClient((request) async {
        if (request.url.path == '/v1/sessions/demo') {
          return http.Response(
            jsonEncode({
              'token': 'test',
              'user': {'id': 'parent'},
            }),
            200,
          );
        }
        if (request.url.path == '/v1/me') {
          return http.Response(
            jsonEncode({
              'role': 'parent',
              'children': [
                {'id': 'child'},
              ],
            }),
            200,
          );
        }
        sources.add(request.url.queryParameters['source']);
        return http.Response(
          jsonEncode(
            request.url.path.endsWith('/latest')
                ? {'status': 'empty'}
                : {'usage': []},
          ),
          200,
        );
      }),
    );
    addTearDown(connection.dispose);
    await connection.signIn('test');
    final data = ParentData(connection, source: 'synthetic');
    addTearDown(data.dispose);
    await data.refresh();
    expect(sources, ['synthetic', 'synthetic']);
  });

  test('reads and saves a usage goal without claiming enforcement', () async {
    var saved = false;
    final connection = CommunityConnection(
      'https://example.test',
      client: MockClient((request) async {
        if (request.url.path == '/v1/sessions/demo') {
          return http.Response(
            jsonEncode({
              'token': 'test',
              'user': {'id': 'parent'},
            }),
            200,
          );
        }
        if (request.url.path == '/v1/me') {
          return http.Response(
            jsonEncode({
              'role': 'parent',
              'children': [
                {'id': 'child'},
              ],
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/latest')) {
          return http.Response(jsonEncode({'status': 'empty'}), 200);
        }
        if (request.url.path.endsWith('/usage')) {
          return http.Response(jsonEncode({'usage': []}), 200);
        }
        if (request.method == 'PUT') {
          expect(jsonDecode(request.body), {
            'dailyLimitMs': 3600000,
            'appKey': '',
          });
          saved = true;
          return http.Response(
            jsonEncode({
              'appKey': null,
              'dailyLimitMs': 3600000,
              'enforced': false,
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'goals': saved
                ? [
                    {
                      'appKey': null,
                      'dailyLimitMs': 3600000,
                      'enforced': false,
                    },
                  ]
                : [],
          }),
          200,
        );
      }),
    );
    addTearDown(connection.dispose);
    await connection.signIn('test');
    final data = ParentData(connection);
    addTearDown(data.dispose);
    await data.refresh();
    await data.saveGoal(minutes: 60);
    expect(data.goals.single['dailyLimitMs'], 3600000);
    expect(data.goals.single['enforced'], false);
  });
}
