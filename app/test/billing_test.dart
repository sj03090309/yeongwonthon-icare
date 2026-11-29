import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icare_home/features/billing/billing_data.dart';
import 'package:icare_home/features/billing/plan_switch.dart';
import 'package:icare_home/features/parent_home/community_connection.dart';
import 'package:icare_home/features/parent_home/session_store.dart';
import 'package:material_ui/material_ui.dart';

const _prices = {'basic': 0, 'blue': 9900, 'gold': 19900};
const _blueBenefits = [
  'subscription_badge',
  'detailed_interests',
  'weekly_report',
  'enhanced_recommendations',
];
const _goldBenefits = [
  ..._blueBenefits,
  'monthly_report',
  'multi_child_analysis',
];

Map<String, Object?> _subscription(String plan) => {
  'planId': plan,
  'status': 'active',
  'monthlyPriceKrw': _prices[plan],
  'billingMode': 'simulated',
  'badge': plan == 'basic' ? null : plan,
  'availableBenefits': _goldBenefits,
  'entitlements': {
    'subscriptionBadge': plan != 'basic',
    'detailedInterests': plan != 'basic',
    'weeklyReport': plan != 'basic',
    'enhancedRecommendations': plan != 'basic',
    'monthlyReport': plan == 'gold',
    'multiChildAnalysis': plan == 'gold',
  },
};

Map<String, Object?> _catalog() => {
  'billingMode': 'simulated',
  'currency': 'KRW',
  'availableBenefits': _goldBenefits,
  'plans': [
    for (final plan in _prices.entries)
      {
        'planId': plan.key,
        'displayName': plan.key.toUpperCase(),
        'monthlyPriceKrw': plan.value,
        'badge': plan.key == 'basic' ? null : plan.key,
        'benefits': switch (plan.key) {
          'blue' => _blueBenefits,
          'gold' => _goldBenefits,
          _ => [],
        },
      },
  ],
};

http.Response _json(Map<String, Object?> data, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(data)), status);

class _MemoryStore implements SessionStore {
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String data) async {
    value = data;
  }

  @override
  Future<void> clear() async {
    value = null;
  }
}

void main() {
  testWidgets('내 정보와 PASS는 서버 상품과 변경 결과를 함께 표시한다', (tester) async {
    var plan = 'basic';
    final transitions = <String>[];
    final store = _MemoryStore();
    Future<http.Response> reply(http.Request request) async {
      switch (request.url.path) {
        case '/v1/sessions/demo':
          return _json({
            'token': 'session',
            'user': {'id': 'parent'},
          });
        case '/v1/me':
          return _json({
            'id': 'parent',
            'role': 'parent',
            'subscription': _subscription(plan),
          });
        case '/v1/me/subscription':
          return _json(_subscription(plan));
        case '/v1/billing/plans':
          return _json(_catalog());
        case '/v1/billing/demo-checkout':
          final body = jsonDecode(request.body) as Map;
          expect(body.keys, ['planId']);
          expect(request.headers['idempotency-key'], isNotEmpty);
          expect(request.headers['authorization'], 'Bearer session');
          plan = body['planId'] as String;
          transitions.add(plan);
          return _json(_subscription(plan));
        case '/v1/billing/cancel':
          expect(jsonDecode(request.body), isEmpty);
          expect(request.headers['idempotency-key'], isNotEmpty);
          plan = 'basic';
          transitions.add(plan);
          return _json(_subscription(plan));
        default:
          fail('Unexpected path ${request.url.path}');
      }
    }

    final connection = CommunityConnection(
      'https://example.test',
      sessionStore: store,
      client: MockClient(reply),
    );
    addTearDown(connection.dispose);
    await connection.signIn('demo');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ParentAccount(connection: connection)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('무료 · 가상 구독'), findsOneWidget);
    expect(find.text('자녀 연결 코드 발급'), findsOneWidget);
    expect(find.text('지원용 계정 ID'), findsOneWidget);
    await tester.tap(find.text('플랜 비교'));
    await tester.pumpAndSettle();
    expect(find.text('가상 구독 · 실제 결제 없음'), findsOneWidget);
    expect(find.text('무료 이용권'), findsOneWidget);
    expect(find.text('이용 중'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '현재 이용 중'))
          .onPressed,
      isNull,
    );

    Finder option(String name) => find.descendant(
      of: find.byType(BillingPlanSwitch),
      matching: find.text(name),
    );

    final thumb = find.byKey(const ValueKey('plan-switch-thumb'));
    final initialThumb = tester.getRect(thumb);
    await tester.tap(option('BLUE'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    expect(tester.getSize(thumb).width, greaterThan(initialThumb.width));
    await tester.pumpAndSettle();
    expect(tester.getRect(thumb).left, closeTo(initialThumb.right, .1));

    await tester.tap(find.widgetWithText(FilledButton, 'BLUE PASS 체험하기'));
    await tester.pumpAndSettle();
    expect(find.text('이용권 변경 확인'), findsOneWidget);
    expect(find.text('월 9,900원'), findsOneWidget);
    expect(find.text('실제 청구 금액'), findsOneWidget);
    expect(find.text('0원'), findsOneWidget);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(transitions, isEmpty);

    Future<void> change(String name, String action) async {
      final previousPlan = connection.billing?.subscription?.id;
      final row = option(name);
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(connection.billing?.subscription?.id, previousPlan);
      await tester.tap(find.widgetWithText(FilledButton, action));
      await tester.pumpAndSettle();
      expect(find.textContaining('실제 결제가 발생하지 않아요.'), findsOneWidget);
      await tester.tap(find.text('변경 확인'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, '현재 이용 중'), findsOneWidget);
      expect(
        find.text(
          name == 'BASIC' ? 'BASIC 이용권으로 변경되었습니다.' : '$name 플랜 가입이 완료되었습니다.',
        ),
        findsOneWidget,
      );
    }

    await change('BLUE', 'BLUE PASS 체험하기');
    await change('GOLD', 'GOLD PASS 체험하기');
    expect(find.text('상세 월간 리포트'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('GOLD 이용권'), findsOneWidget);
    expect(find.text('월 19,900원 · 가상 구독'), findsOneWidget);

    final restored = CommunityConnection(
      'https://example.test',
      sessionStore: store,
      client: MockClient(reply),
    );
    addTearDown(restored.dispose);
    await restored.restore();
    expect(restored.billing?.subscription?.id, BillingPlanId.gold);
    expect(restored.billing?.subscription?.visibleBadge, BillingPlanId.gold);

    await tester.tap(find.text('GOLD 이용권'));
    await tester.pumpAndSettle();
    await change('BASIC', 'BASIC으로 변경');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('BASIC 이용권'), findsOneWidget);
    expect(connection.billing?.subscription?.visibleBadge, isNull);
    expect(transitions, ['blue', 'gold', 'basic']);
  });

  testWidgets('동작 줄이기를 켜면 이용권 선택 표시가 즉시 이동한다', (tester) async {
    final catalog = BillingCatalog.fromJson(_catalog());
    var selected = BillingPlanId.basic;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => BillingPlanSwitch(
              plans: catalog.plans,
              selected: selected,
              onSelected: (id) => setState(() => selected = id),
            ),
          ),
        ),
      ),
    );
    final thumb = find.byKey(const ValueKey('plan-switch-thumb'));
    final initialThumb = tester.getRect(thumb);
    await tester.tap(find.text('GOLD'));
    await tester.pump();
    expect(
      tester.getRect(thumb).left,
      closeTo(initialThumb.left + 2 * initialThumb.width, .1),
    );
    expect(tester.getSize(thumb).width, closeTo(initialThumb.width, .1));
  });

  test('응답 유실 후 기존 등급을 유지하고 같은 키로 재시도한다', () async {
    final keys = <String>[];
    var serverPlan = 'basic';
    final connection = CommunityConnection(
      'https://example.test',
      client: MockClient((request) async {
        switch (request.url.path) {
          case '/v1/sessions/demo':
            return _json({
              'token': 'session',
              'user': {'id': 'parent'},
            });
          case '/v1/me/subscription':
            return _json(_subscription(serverPlan));
          case '/v1/billing/plans':
            return _json(_catalog());
          case '/v1/billing/demo-checkout':
            expect(jsonDecode(request.body), {'planId': 'blue'});
            keys.add(request.headers['idempotency-key']!);
            serverPlan = 'blue';
            if (keys.length == 1) throw http.ClientException('response lost');
            return _json(_subscription(serverPlan));
          default:
            fail('Unexpected path ${request.url.path}');
        }
      }),
    );
    addTearDown(connection.dispose);
    await connection.signIn('demo');
    final billing = connection.billing!;
    await billing.refreshPass();
    await billing.change(BillingPlanId.blue);
    expect(billing.subscription?.id, BillingPlanId.basic);
    expect(billing.pendingTarget, BillingPlanId.blue);
    expect(billing.canChange(BillingPlanId.gold), isFalse);
    await billing.refreshSubscription();
    expect(billing.subscription?.id, BillingPlanId.blue);
    expect(billing.canChange(BillingPlanId.blue), isFalse);
    await billing.retryPending();
    expect(keys, hasLength(2));
    expect(keys.first, keys.last);
    expect(billing.pendingTarget, isNull);
    expect(billing.canChange(BillingPlanId.gold), isTrue);
  });

  test('서버가 중복 요청을 거부하면 현재 등급을 유지하며 새 요청으로 회복한다', () async {
    final keys = <String>[];
    final connection = CommunityConnection(
      'https://example.test',
      client: MockClient((request) async {
        switch (request.url.path) {
          case '/v1/sessions/demo':
            return _json({
              'token': 'session',
              'user': {'id': 'parent'},
            });
          case '/v1/me/subscription':
            return _json(_subscription('basic'));
          case '/v1/billing/plans':
            return _json(_catalog());
          case '/v1/billing/demo-checkout':
            keys.add(request.headers['idempotency-key']!);
            return keys.length == 1
                ? _json({}, 409)
                : _json(_subscription('blue'));
          default:
            fail('Unexpected path ${request.url.path}');
        }
      }),
    );
    addTearDown(connection.dispose);
    await connection.signIn('demo');
    final billing = connection.billing!;
    await billing.refreshPass();
    await billing.change(BillingPlanId.blue);
    expect(billing.subscription?.id, BillingPlanId.basic);
    expect(billing.changeError, contains('충돌'));
    expect(billing.pendingTarget, isNull);
    await billing.refreshPass();
    await billing.change(BillingPlanId.blue);
    expect(keys, hasLength(2));
    expect(keys.first, isNot(keys.last));
    expect(billing.subscription?.id, BillingPlanId.blue);
  });

  test('이전 계정의 늦은 응답과 만료 세션의 상태를 제거한다', () async {
    final oldResponse = Completer<http.Response>();
    var expired = false;
    final connection = CommunityConnection(
      'https://example.test',
      client: MockClient((request) async {
        if (request.url.path == '/v1/sessions/demo') {
          final account = (jsonDecode(request.body) as Map)['demo_access_code'];
          return _json({
            'token': account,
            'user': {'id': account},
          });
        }
        expect(request.url.path, '/v1/me/subscription');
        if (request.headers['authorization'] == 'Bearer account-a') {
          return oldResponse.future;
        }
        return expired ? _json({}, 401) : _json(_subscription('basic'));
      }),
    );
    addTearDown(connection.dispose);
    await connection.signIn('account-a');
    final billing = connection.billing!;
    final pending = billing.refreshSubscription();
    await connection.signIn('account-b');
    expect(billing.subscription, isNull);
    await billing.refreshSubscription();
    oldResponse.complete(_json(_subscription('gold')));
    await pending;
    expect(billing.subscription?.id, BillingPlanId.basic);
    expired = true;
    await billing.refreshSubscription();
    expect(connection.supportId, isNull);
    expect(billing.subscription, isNull);
    expect(billing.connected, isFalse);
  });
}
