import 'dart:convert';
import 'dart:io';
import 'dart:ui' show SemanticsRole;

import 'package:flutter_test/flutter_test.dart';
import 'package:icare_home/features/billing/plan_switch.dart';
import 'package:icare_home/features/parent_home/session_store.dart';
import 'package:icare_home/main.dart' as app;
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('부모 앱에서 가족 기록·커뮤니티·PASS를 열고 세션을 복구한다', (tester) async {
    const base = String.fromEnvironment('ICARE_API_BASE_URL');
    expect(
      base,
      'http://127.0.0.1:18811',
      reason:
          '--dart-define=ICARE_API_BASE_URL=http://127.0.0.1:18811 을 사용하세요.',
    );
    final api = _ParentApi();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 18811);
    addTearDown(() => server.close(force: true));
    server.listen(api.handle);

    final session = SecureSessionStore('$base#parent');
    await session.clear();
    addTearDown(session.clear);

    Future<void> waitFor(Finder finder) async {
      final timer = Stopwatch()..start();
      while (finder.evaluate().isEmpty &&
          timer.elapsed < const Duration(seconds: 10)) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(finder, findsOneWidget, reason: api.unexpected.join('\n'));
      await tester.pumpAndSettle();
    }

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pump();
    }

    Future<void> tab(String label) => tap(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.role == SemanticsRole.tab &&
            widget.properties.label == label,
      ),
    );

    await app.runIcareApp(const app.IcareApp(parentHomeEntry: true));
    await tester.pump();
    await waitFor(find.text('내 정보에서 로그인'));
    await tab('내 정보');
    await tester.enterText(find.byType(TextField), 'parent-smoke');
    await tap(find.widgetWithText(FilledButton, '로그인'));
    await waitFor(find.text('자녀 연결 코드 발급'));
    await tap(find.text('자녀 연결 코드 발급'));
    await waitFor(find.text('TEST1234'));
    await tap(find.text('닫기'));
    await tester.pumpAndSettle();

    await tab('홈');
    await waitFor(find.text('종이 공예'));
    expect(find.text('오늘 건넬 질문'), findsOneWidget);
    await tab('분석');
    await waitFor(find.text('최근 7일 이용 기록'));
    expect(find.text('25분'), findsOneWidget);
    await tap(find.text('최근 7일 이용 기록'));
    await waitFor(find.text('날짜별 이용 기록'));
    await tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    await tab('커뮤니티');
    await waitFor(find.text('주말 가족 산책'));
    await tap(find.text('주말 가족 산책'));
    await waitFor(
      find.byWidgetPredicate(
        (widget) => widget is Text && widget.semanticsLabel == '공원에서 같이 걸었어요.',
      ),
    );
    await tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    await tab('내 정보');
    await waitFor(find.text('플랜 비교'));
    await tap(find.text('플랜 비교'));
    final blue = find.descendant(
      of: find.byType(BillingPlanSwitch),
      matching: find.text('BLUE'),
    );
    await waitFor(blue);
    await tap(blue);
    await tester.pumpAndSettle();
    await tap(find.text('BLUE PASS 체험하기'));
    await waitFor(find.text('실제 청구 금액'));
    expect(find.text('0원'), findsOneWidget);
    await tap(find.text('변경 확인'));
    await waitFor(find.widgetWithText(FilledButton, '현재 이용 중'));
    expect(api.plan, 'blue');
    expect(await session.read(), isNotNull);

    // 새 앱 위젯의 세션은 실제 보안 저장소에서 다시 읽는다.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(const app.IcareApp(parentHomeEntry: true));
    await waitFor(find.text('종이 공예'));
    await tab('내 정보');
    await waitFor(find.text('BLUE 이용권'));
    expect(api.signIns, 1);
    expect(api.unexpected, isEmpty);
    expect(tester.takeException(), isNull);
  });
}

class _ParentApi {
  static const _prices = {'basic': 0, 'blue': 9900, 'gold': 19900};
  final unexpected = <String>[];
  var plan = 'basic';
  var signIns = 0;

  Map<String, Object?> get subscription => {
    'planId': plan,
    'status': 'active',
    'monthlyPriceKrw': _prices[plan],
    'billingMode': 'simulated',
    'badge': plan == 'basic' ? null : plan,
    'availableBenefits': ['subscription_badge'],
    'entitlements': {'subscriptionBadge': plan != 'basic'},
  };

  Future<void> handle(HttpRequest request) async {
    final response = request.response;
    response.headers.contentType = ContentType.json;
    try {
      response.write(jsonEncode(await _reply(request)));
    } catch (error) {
      unexpected.add('${request.method} ${request.uri}: $error');
      response.statusCode = HttpStatus.badRequest;
      response.write('{}');
    }
    await response.close();
  }

  Future<Map<String, Object?>> _reply(HttpRequest request) async {
    final route = (request.method, request.uri.path);
    if (route == ('POST', '/v1/sessions/demo')) {
      final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
      if (body['role'] != 'parent' ||
          body['demo_access_code'] != 'parent-smoke') {
        throw StateError('예상한 부모 계정이 아닙니다.');
      }
      signIns++;
      return {
        'token': 'smoke-parent-token',
        'user': {'id': 'parent'},
      };
    }
    if (request.headers.value(HttpHeaders.authorizationHeader) !=
        'Bearer smoke-parent-token') {
      throw StateError('부모 세션이 없습니다.');
    }
    switch (route) {
      case ('GET', '/v1/me'):
        return {
          'id': 'parent',
          'role': 'parent',
          'family': {'id': 'test-family'},
          'children': [
            {'id': 'child', 'displayName': '하린'},
          ],
          'subscription': subscription,
        };
      case ('POST', '/v1/families/test-family/invites'):
        return {'code': 'TEST1234', 'expiresAt': '2099-01-01T12:00:00Z'};
      case ('GET', '/v1/children/child/reports/latest'):
        return {
          'source': 'live',
          'status': 'ready',
          'interests': [
            {'keyword': '종이 공예', 'description': '함께 만들기를 즐겨요.'},
          ],
          'actions': [
            {'kind': 'conversation', 'title': '어떤 모양을 만들고 싶어?'},
          ],
        };
      case ('GET', '/v1/children/child/usage'):
        return {
          'source': 'live',
          'usage': [
            {
              'localDate': request.uri.queryParameters['to'],
              'appKey': '그림 그리기',
              'durationMs': 25 * 60 * 1000,
            },
          ],
        };
      case ('GET', '/v1/posts'):
        return {
          'posts': [
            {'id': 'walk', 'title': '주말 가족 산책', 'authorAlias': '보호자'},
          ],
        };
      case ('GET', '/v1/posts/walk'):
        return {
          'title': '주말 가족 산책',
          'body': '공원에서 같이 걸었어요.',
          'authorAlias': '보호자',
        };
      case ('GET', '/v1/me/subscription'):
        return subscription;
      case ('GET', '/v1/billing/plans'):
        return {
          'billingMode': 'simulated',
          'currency': 'KRW',
          'availableBenefits': ['subscription_badge'],
          'plans': [
            for (final entry in _prices.entries)
              {
                'planId': entry.key,
                'displayName': entry.key.toUpperCase(),
                'monthlyPriceKrw': entry.value,
                'benefits': <String>[],
              },
          ],
        };
      case ('POST', '/v1/billing/demo-checkout'):
        final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
        if (body['planId'] != 'blue' ||
            request.headers.value('idempotency-key')?.isNotEmpty != true) {
          throw StateError('BLUE PASS 변경 요청을 확인할 수 없습니다.');
        }
        plan = 'blue';
        return subscription;
      default:
        throw StateError('테스트에서 처리하지 않는 경로입니다.');
    }
  }
}
