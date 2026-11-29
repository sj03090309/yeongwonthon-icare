import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icare_home/features/parent_home/community_connection.dart';
import 'package:icare_home/features/parent_home/family_insights.dart';
import 'package:icare_home/features/parent_home/usage_day.dart';
import 'package:material_ui/material_ui.dart';

final _hours = find.byKey(const ValueKey('goal-hours-wheel'));
final _minutes = find.byKey(const ValueKey('goal-minutes-wheel'));
final _save = find.widgetWithText(FilledButton, '목표 저장');

FixedExtentScrollController _controller(WidgetTester tester, Finder wheel) =>
    tester
            .widget<ListWheelScrollView>(
              find.descendant(
                of: wheel,
                matching: find.byType(ListWheelScrollView),
              ),
            )
            .controller!
        as FixedExtentScrollController;

Future<List<int>> _openGoal(
  WidgetTester tester, {
  int? initialMinutes,
  bool failFirstRead = false,
}) async {
  final writes = <int>[];
  var savedLimit = initialMinutes == null ? null : initialMinutes * 60000;
  final api = CommunityConnection(
    'http://localhost',
    client: MockClient((r) async {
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
            final limit = (jsonDecode(r.body) as Map)['dailyLimitMs'] as int;
            writes.add(limit);
            savedLimit = limit;
            data = {'enforced': false};
          } else if (failFirstRead) {
            failFirstRead = false;
            return http.Response('{}', 500);
          } else {
            data = {
              'goals': [
                if (savedLimit != null)
                  {
                    'appKey': null,
                    'dailyLimitMs': savedLimit,
                    'enforced': false,
                  },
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
  final entry = find.text('사용 목표');
  await tester.ensureVisible(entry);
  await tester.pumpAndSettle();
  await tester.tap(entry);
  await tester.pumpAndSettle();
  return writes;
}

void main() {
  testWidgets('드럼이 멈춘 뒤의 목표만 저장하고 다시 열면 복원한다', (tester) async {
    final writes = await _openGoal(tester, initialMinutes: 60);
    expect(find.text('선택한 목표 · 1시간'), findsOneWidget);
    expect(find.textContaining('자동으로 제한하지'), findsOneWidget);
    final wheel = _controller(tester, _minutes);
    final gesture = await tester.startGesture(tester.getCenter(_minutes));
    await gesture.moveBy(const Offset(0, -20));
    await gesture.moveBy(const Offset(0, -105));
    await tester.pump();
    expect(find.text('시간 고르는 중'), findsOneWidget);
    expect(tester.widget<FilledButton>(_save).onPressed, isNull);
    expect(writes, isEmpty);
    await gesture.up();
    await tester.pumpAndSettle();
    final limit = (60 + wheel.selectedItem) * 60000;
    expect(limit, greaterThan(3600000));
    final selected = '선택한 목표 · ${formatUsageDuration(limit)}';
    expect(find.text(selected), findsOneWidget);
    await tester.tap(_save);
    await tester.pumpAndSettle();
    expect(find.text('목표를 저장했어요.'), findsOneWidget);
    expect(writes, [limit]);
    await tester.tap(find.text('닫기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('사용 목표'));
    await tester.pumpAndSettle();
    expect(find.text(selected), findsOneWidget);
  });

  testWidgets('24시간에는 분 선택을 00으로 맞추고 상한만 저장한다', (tester) async {
    final writes = await _openGoal(tester, initialMinutes: 23 * 60 + 59);
    expect(find.text('선택한 목표 · 23시간 59분'), findsOneWidget);
    _controller(tester, _hours).jumpToItem(24);
    await tester.pumpAndSettle();
    expect(find.text('선택한 목표 · 24시간'), findsOneWidget);
    expect(_minutes, findsNothing);
    expect(find.text('00분'), findsOneWidget);
    await tester.tap(_save);
    await tester.pumpAndSettle();
    expect(writes, [86400000]);
    _controller(tester, _hours).jumpToItem(23);
    await tester.pumpAndSettle();
    expect(find.text('선택한 목표 · 23시간'), findsOneWidget);
    expect(_controller(tester, _minutes).selectedItem, 0);
  });

  testWidgets('조회 실패 후 다시 읽고 빈 목표를 0분으로 저장한다', (tester) async {
    final writes = await _openGoal(tester, failFirstRead: true);
    expect(_hours, findsNothing);
    expect(tester.widget<FilledButton>(_save).onPressed, isNull);
    await tester.tap(find.text('다시 확인'));
    await tester.pumpAndSettle();
    expect(find.text('선택한 목표 · 0분'), findsOneWidget);
    await tester.tap(_save);
    await tester.pumpAndSettle();
    expect(writes, [0]);
  });

  testWidgets('큰 글씨와 동작 줄이기에서 접근성으로 분을 한 칸 조절한다', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _openGoal(tester, initialMinutes: 90);
    final minuteSemantics = find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.label == '분',
    );
    expect(tester.widget<Semantics>(minuteSemantics).properties.value, '30분');
    tester.widget<Semantics>(minuteSemantics).properties.onIncrease!();
    await tester.pump();
    expect(find.text('선택한 목표 · 1시간 31분'), findsOneWidget);
    expect(tester.widget<Semantics>(minuteSemantics).properties.value, '31분');
    expect(tester.takeException(), isNull);
  });
}
