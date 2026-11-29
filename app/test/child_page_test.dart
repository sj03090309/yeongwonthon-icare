import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icare_home/features/child/child_connection_page.dart';
import 'package:icare_home/features/parent_home/community_connection.dart';
import 'package:icare_home/features/parent_home/session_store.dart';
import 'package:icare_home/platform/device_bridge.dart';
import 'package:material_ui/material_ui.dart';

class SavedSession implements SessionStore {
  @override
  Future<String?> read() async => jsonEncode({'token': 'saved'});
  @override
  Future<void> write(String data) async {}
  @override
  Future<void> clear() async {}
}

class EnrollmentSessionStore implements SessionStore {
  EnrollmentSessionStore([this.data]);

  String? data;

  @override
  Future<String?> read() async => data;

  @override
  Future<void> write(String data) async => this.data = data;

  @override
  Future<void> clear() async => data = null;
}

void main() {
  testWidgets('fresh Android child enrolls after code entry and consent', (
    tester,
  ) async {
    final store = EnrollmentSessionStore();
    final paths = <String>[];
    final connection = CommunityConnection(
      'https://example.test',
      role: 'child',
      childEnrollmentEnabled: true,
      sessionStore: store,
      client: MockClient((request) async {
        paths.add(request.url.path);
        if (request.url.path == '/v1/sessions/child') {
          expect(request.method, 'POST');
          final savedDevice = jsonDecode(store.data!)['device'];
          expect(savedDevice, matches(RegExp(r'^[0-9a-f]{64}$')));
          expect(jsonDecode(request.body), {
            'device_credential': savedDevice,
            'code': 'ABC123',
            'consentVersion': 'v1',
            'scopes': ['usage'],
            'displayName': '하린',
          });
          return http.Response(
            '{"token":"enrolled","user":{"id":"child","role":"child"}}',
            200,
          );
        }
        expect(request.url.path, '/v1/me');
        expect(request.headers['authorization'], 'Bearer enrolled');
        return http.Response(
          '{"id":"child","role":"child","family":{"id":"family"},"scopes":["usage"]}',
          200,
        );
      }),
    );
    addTearDown(connection.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ChildConnectionPage(
          connection: connection,
          deviceBridge: DeviceBridge(android: false),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('테스트 접속 코드'), findsNothing);
    expect(find.text('가족 연결 코드'), findsOneWidget);
    expect(find.text('QR 코드로 입력'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'ABC123');
    await tester.enterText(find.byType(TextField).last, '하린');
    final connectButton = find.widgetWithText(FilledButton, '가족 연결');
    expect(tester.widget<FilledButton>(connectButton).onPressed, isNull);
    expect(paths, isEmpty);
    await tester.ensureVisible(find.byType(CheckboxListTile));
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    await tester.ensureVisible(connectButton);
    await tester.tap(connectButton);
    await tester.pumpAndSettle();
    expect(paths, ['/v1/sessions/child', '/v1/me']);
    expect(find.text('연결됨'), findsOneWidget);
    expect(jsonDecode(store.data!), containsPair('token', 'enrolled'));
    expect(jsonDecode(store.data!), containsPair('id', 'child'));
  });

  test(
    'an expired child session is renewed with the saved device key',
    () async {
      final device = 'a' * 64;
      final store = EnrollmentSessionStore(
        jsonEncode({'token': 'expired', 'id': 'child', 'device': device}),
      );
      final paths = <String>[];
      final connection = CommunityConnection(
        'https://example.test',
        role: 'child',
        childEnrollmentEnabled: true,
        sessionStore: store,
        client: MockClient((request) async {
          paths.add(request.url.path);
          if (request.url.path == '/v1/me') {
            expect(request.headers['authorization'], 'Bearer expired');
            return http.Response('{}', 401);
          }
          expect(request.url.path, '/v1/sessions/child');
          expect(request.headers['authorization'], isNull);
          expect(jsonDecode(request.body), {'device_credential': device});
          return http.Response(
            '{"token":"renewed","user":{"id":"child","role":"child"}}',
            200,
          );
        }),
      );
      addTearDown(connection.dispose);
      await connection.restore();
      expect(paths, ['/v1/me', '/v1/sessions/child']);
      expect(connection.supportId, 'child');
      expect(connection.restoreFailure, isNull);
      expect(jsonDecode(store.data!), {
        'token': 'renewed',
        'id': 'child',
        'device': device,
      });
    },
  );

  testWidgets('restored session can retry a failed family lookup', (
    tester,
  ) async {
    var calls = 0;
    final connection = CommunityConnection(
      'https://example.test',
      role: 'child',
      sessionStore: SavedSession(),
      client: MockClient((request) async {
        calls++;
        if (calls == 2) return http.Response('{}', 503);
        return http.Response(
          jsonEncode({
            'id': 'child',
            'role': 'child',
            'family': {'id': 'family'},
            'scopes': ['usage'],
          }),
          200,
        );
      }),
    );
    addTearDown(connection.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ChildConnectionPage(
          connection: connection,
          deviceBridge: DeviceBridge(android: false),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('가족 상태 다시 확인'), findsOneWidget);
    expect(find.text('가족 연결'), findsNothing);
    await tester.tap(find.text('가족 상태 다시 확인'));
    await tester.pumpAndSettle();
    expect(find.text('연결됨'), findsOneWidget);
  });
  testWidgets('child joins a family after reviewing the usage consent', (
    tester,
  ) async {
    var joined = false, usageConsent = true;
    final revokeKeys = <String>[];
    final connection = CommunityConnection(
      'https://example.test',
      role: 'child',
      client: MockClient((request) async {
        if (request.url.path == '/v1/sessions/demo') {
          return http.Response(
            jsonEncode({
              'token': 'child-token',
              'user': {'id': 'child'},
            }),
            200,
          );
        }
        if (request.url.path == '/v1/me') {
          return http.Response(
            jsonEncode({
              'id': 'child',
              'role': 'child',
              'family': joined ? {'id': 'family'} : null,
              'scopes': joined && usageConsent ? ['usage'] : [],
            }),
            200,
          );
        }
        if (request.url.path == '/v1/me/consent') {
          expect(request.method, 'PUT');
          final enabled = jsonDecode(request.body)['enabled'] as bool;
          final key = request.headers['idempotency-key'];
          if (!enabled) {
            expect(key, matches(RegExp(r'^[0-9a-f]{64}$')));
            revokeKeys.add(key!);
            if (revokeKeys.length == 1) return http.Response('{}', 503);
            if (revokeKeys.length == 2) {
              expect(key, revokeKeys.first);
              return http.Response('{"enabled":false,"duplicate":true}', 200);
            }
            expect(key, isNot(revokeKeys.first));
          } else {
            expect(key, isNull);
          }
          usageConsent = enabled;
          return http.Response(jsonEncode({'enabled': enabled}), 200);
        }
        expect(jsonDecode(request.body)['scopes'], ['usage']);
        expect(jsonDecode(request.body)['displayName'], '하린');
        joined = true;
        return http.Response(
          jsonEncode({'familyId': 'family', 'membershipStatus': 'active'}),
          200,
        );
      }),
    );
    addTearDown(connection.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ChildConnectionPage(
          connection: connection,
          deviceBridge: DeviceBridge(android: false),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'test');
    await tester.tap(find.text('접속'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'ABC123');
    await tester.enterText(find.byType(TextField).last, '하린');
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '가족 연결'))
          .onPressed,
      isNull,
    );
    await tester.ensureVisible(find.byType(CheckboxListTile));
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('가족 연결'));
    await tester.tap(find.text('가족 연결'));
    await tester.pumpAndSettle();
    expect(find.text('연결됨'), findsOneWidget);
    expect(find.textContaining('Android 기기에서 지원해요'), findsOneWidget);
    await tester.ensureVisible(find.text('수집 동의 철회'));
    await tester.tap(find.text('수집 동의 철회'));
    await tester.pumpAndSettle();
    expect(find.text('수집 동의 철회'), findsOneWidget);
    await tester.ensureVisible(find.text('수집 동의 철회'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('수집 동의 철회'));
    await tester.pumpAndSettle();
    expect(find.text('수집 동의 철회'), findsOneWidget);
    await tester.ensureVisible(find.text('수집 동의 철회'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('수집 동의 철회'));
    await tester.pumpAndSettle();
    expect(find.text('이용 기록 공유가 꺼졌어요'), findsOneWidget);
    await tester.ensureVisible(find.text('다시 동의하기'));
    await tester.tap(find.text('다시 동의하기'));
    await tester.pumpAndSettle();
    expect(find.text('수집 동의 철회'), findsOneWidget);
  });

  testWidgets(
    'Android bounds and normalizes usage before revocation cancels the upload',
    (tester) async {
      const channel = MethodChannel('icare/device/v1');
      const collectionChannel = MethodChannel('icare/collection');
      final calls = <String>[];
      final sending = Completer<Map<String, dynamic>>();
      final dayStart = DateTime.utc(2026, 11, 28).millisecondsSinceEpoch;
      final deviceEnd = DateTime.utc(2026, 11, 28, 12).millisecondsSinceEpoch;
      var serverTime = dayStart - 60000;
      int? queriedEnd;
      String? scope;
      var uploaded = false, consent = true;
      var confirmUpload = false;
      var permission = false, automaticSharing = false;
      var retryCount = 0;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(collectionChannel, (call) async {
        expect(call.method, 'status');
        return {'enabled': automaticSharing, 'pendingBatches': 0};
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(collectionChannel, null),
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call.method);
            switch (call.method) {
              case 'getCapabilities':
                return {'usageQuerySupported': true, 'usageAccess': permission};
              case 'openUsageAccessSettings':
                permission = true;
                return {'opened': true};
              case 'getCollectionPeriods':
                if (serverTime < dayStart) {
                  throw PlatformException(code: 'CLOCK_MISMATCH');
                }
                return {
                  'status': 'ok',
                  'timeZone': 'UTC',
                  'periods': [
                    {
                      'fromUtcMs': dayStart,
                      'toUtcMs': (serverTime ~/ 60000) * 60000,
                      'comparisonToUtcMs': (serverTime ~/ 60000) * 60000,
                      'comparisonUntil': '11:59',
                    },
                  ],
                };
              case 'prepareActivityUpload':
                scope = call.arguments['scope'] as String;
                expect(scope, matches(RegExp(r'^[0-9a-f]{64}$')));
                return {'epoch': 'version'};
              case 'queryDailyUsage':
                final to = call.arguments['toUtcMs'] as int;
                expect(call.arguments['fromUtcMs'], dayStart);
                expect(
                  to,
                  allOf(lessThanOrEqualTo(serverTime), lessThan(deviceEnd)),
                );
                queriedEnd = to;
                return {
                  'status': 'ok',
                  'quality': 'partial',
                  'period': {
                    'fromUtcMs': call.arguments['fromUtcMs'],
                    'toUtcMs': to,
                    'timeZone': 'UTC',
                  },
                  'rows': [
                    {
                      'localDate': '2026-11-28',
                      'appId': 'com.roblox.client',
                      'appName': 'Roblox',
                      'category': 'game',
                      'categorySource': 'android_os',
                      'durationMs': 1000,
                      'nightDurationMs': 0,
                      'timeBands': {'morning': 1000},
                    },
                    {
                      'localDate': DateTime.fromMillisecondsSinceEpoch(
                        to,
                        isUtc: true,
                      ).toIso8601String().substring(0, 10),
                      'appId': 'private.example.package',
                      'durationMs': 1000,
                      'nightDurationMs': 0,
                      'timeBands': {'morning': 1000},
                    },
                  ],
                };
              case 'uploadActivity':
                expect(call.arguments['scope'], scope);
                expect(call.arguments['epoch'], 'version');
                expect(call.arguments['token'], 'saved');
                expect(call.arguments['origin'], 'https://example.test');
                final payload = call.arguments['payload'] as String?;
                if (payload == null) {
                  retryCount++;
                  return {'uploadedCount': 0};
                }
                expect(payload, isNot(contains('private.example.package')));
                final batch = jsonDecode(payload) as Map;
                expect(batch['source'], 'live');

                final usage = batch['usage'] as List;
                final known = usage.singleWhere(
                  (row) => row['appName'] == 'Roblox',
                );
                expect(known['category'], 'game');
                expect(known['comparison']['until'], '11:59');
                expect(known['comparison']['durationMs'], 1000);
                expect(
                  usage
                      .singleWhere((row) => row['category'] == 'other')
                      .containsKey('appKey'),
                  false,
                );
                expect(
                  DateTime.parse(batch['period']['to'] as String)
                      .millisecondsSinceEpoch,
                  queriedEnd,
                );

                uploaded = true;
                return confirmUpload ? {'uploadedCount': 1} : sending.future;
              case 'withdrawActivityConsent':
                if (scope == null) return {'status': 'NO_PENDING'};
                expect(call.arguments['scope'], scope);
                expect(call.arguments['childId'], 'child');
                if (call.arguments['begin'] == true) {
                  sending.complete({'uploadedCount': 1});
                  return {'status': 'RETRY'};
                }
                consent = false;
                return {'status': 'ACKNOWLEDGED'};
            }
            fail('Unexpected platform call ${call.method}');
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      final connection = CommunityConnection(
        'https://example.test',
        role: 'child',
        sessionStore: SavedSession(),
        client: MockClient((request) async {
          expect(request.url.path, '/v1/me');
          return http.Response(
            jsonEncode({
              'id': 'child',
              'role': 'child',
              'family': {'id': 'family'},
              'scopes': consent ? ['usage'] : [],
              'serverTimeUtcMs': serverTime,
            }),
            200,
          );
        }),
      );
      addTearDown(connection.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ChildConnectionPage(
            connection: connection,
            deviceBridge: DeviceBridge(android: true),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('사용정보 접근'), findsOneWidget);
      await tester.tap(find.text('설정 열기'));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('이용 기록을 보낼 수 있어요'), findsOneWidget);
      expect(find.text('자동 공유가 켜져 있어요'), findsNothing);
      expect(find.text('최근 직접 보낸 시각'), findsNothing);
      expect(find.text('전송 대기'), findsNothing);
      automaticSharing = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('자동 공유가 켜져 있어요'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, '지금 기록 보내기'), findsOneWidget);
      await tester.tap(find.text('지금 기록 보내기'));
      await tester.pumpAndSettle();
      expect(find.text('기기 시간과 날짜를 확인한 뒤 다시 시도하세요.'), findsOneWidget);
      expect(calls, isNot(contains('queryDailyUsage')));
      expect(retryCount, 1);
      expect(uploaded, false);
      serverTime = deviceEnd - 60000;
      confirmUpload = true;
      await tester.tap(find.text('지금 기록 보내기'));
      await tester.pumpAndSettle();
      expect(find.text('이용 기록을 보냈어요.'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
      expect(find.text('최근 직접 보낸 시각'), findsOneWidget);

      confirmUpload = false;
      uploaded = false;
      await tester.tap(find.text('지금 기록 보내기'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(uploaded, true);
      expect(find.text('기록 보내는 중…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pumpAndSettle();
      expect(find.text('기록 보내는 중…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.ensureVisible(find.text('수집 동의 철회'));
      await tester.tap(find.text('수집 동의 철회'));
      await tester.pumpAndSettle();
      expect(calls.last, 'withdrawActivityConsent');
      expect(find.text('지금 기록 보내기'), findsNothing);
      expect(find.text('중단 요청 다시 보내기'), findsOneWidget);
      await tester.ensureVisible(find.text('중단 요청 다시 보내기'));
      await tester.tap(find.text('중단 요청 다시 보내기'));
      await tester.pumpAndSettle();
      expect(find.text('이용 기록 공유가 꺼졌어요'), findsOneWidget);
      expect(find.text('이용 기록을 보냈어요.'), findsNothing);
      expect(find.byIcon(Icons.check_circle_rounded), findsNothing);
    },
  );
}
