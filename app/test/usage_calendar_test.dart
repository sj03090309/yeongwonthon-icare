import 'package:flutter_test/flutter_test.dart';
import 'package:icare_home/features/parent_home/usage_calendar.dart';
import 'package:icare_home/features/parent_home/usage_day.dart';
import 'package:material_ui/material_ui.dart';

Finder day(int month, int date) => find.byWidgetPredicate(
  (widget) =>
      widget is Semantics &&
      (widget.properties.label?.startsWith('2026년 $month월 $date일,') ?? false),
);

void main() {
  Widget page() => MaterialApp(
    home: UsageCalendarPage(
      days: demoUsageDays,
      through: demoUsageThrough,
      sourceLabel: '예시 데이터',
    ),
  );

  testWidgets('날짜별 합계와 앱 기록을 표시하며 빈 날짜와 기준일 이후를 구분한다', (tester) async {
    await tester.pumpWidget(page());
    expect(find.text('기록된 이용시간 2시간'), findsOneWidget);
    expect(find.text('영상 콘텐츠'), findsOneWidget);

    await tester.tap(day(11, 27));
    await tester.pumpAndSettle();
    expect(find.text('기록된 이용시간 1시간'), findsOneWidget);
    expect(find.text('영상 콘텐츠'), findsNothing);

    await tester.tap(day(11, 26));
    await tester.pumpAndSettle();
    expect(find.text('11월 26일에는 이용 기록이 없어요.'), findsOneWidget);
    expect(find.text('기록된 이용시간 0분'), findsNothing);
    expect(day(11, 29), findsNothing);
    await tester.tap(find.text('달력 보기'));
    await tester.pumpAndSettle();
    expect(tester.widget<Semantics>(day(11, 29)).properties.enabled, false);
    expect(
      tester
          .widget<IconButton>(
            find.byWidgetPredicate(
              (widget) => widget is IconButton && widget.tooltip == '다음 달',
            ),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('달력 접기'));
    await tester.pumpAndSettle();
    expect(day(11, 29), findsNothing);
    expect(find.text('11월 26일에는 이용 기록이 없어요.'), findsOneWidget);
  });

  testWidgets('기간은 시작과 종료일을 포함하고 기록된 날만 합산한다', (tester) async {
    await tester.pumpWidget(page());
    await tester.tap(find.text('기간 선택'));
    await tester.pumpAndSettle();
    expect(find.text('시작 날짜를 선택하세요.'), findsOneWidget);
    expect(find.text('기간을 선택하면 이용 기록이 표시돼요.'), findsNothing);
    await tester.tap(day(11, 28));
    await tester.pumpAndSettle();
    expect(find.text('종료 날짜를 선택하세요.'), findsOneWidget);
    await tester.tap(day(11, 26));
    await tester.pumpAndSettle();
    expect(find.text('11월 26일 ~ 11월 28일'), findsOneWidget);
    expect(find.text('기록된 이용시간 3시간 · 2/3일 기록'), findsOneWidget);
    expect(find.text('11월 27일'), findsOneWidget);
    expect(find.text('11월 28일'), findsOneWidget);
    expect(tester.widget<Semantics>(day(11, 27)).properties.selected, true);
    await tester.tap(day(11, 28));
    await tester.pumpAndSettle();
    expect(find.text('시작 날짜를 선택하세요.'), findsOneWidget);
  });

  testWidgets('끌어서 기간 끝을 선택한다', (tester) async {
    await tester.pumpWidget(page());
    await tester.tap(find.text('기간 선택'));
    await tester.pumpAndSettle();
    final start = tester.getCenter(day(11, 27));
    final end = tester.getCenter(day(11, 28));
    await tester.timedDragFrom(
      start,
      end - start,
      const Duration(milliseconds: 350),
    );
    await tester.pumpAndSettle();
    expect(find.text('11월 27일 ~ 11월 28일'), findsOneWidget);
    expect(find.text('기록된 이용시간 3시간 · 2/2일 기록'), findsOneWidget);
  });

  testWidgets('좁은 화면의 큰 글씨와 동작 줄이기에서 월 이동과 스크롤이 동작한다', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(page());
    await tester.tap(find.text('달력 보기'));
    await tester.pump();
    await tester.tap(find.byTooltip('이전 달'));
    await tester.pump();
    expect(find.text('2026년 10월'), findsOneWidget);
    expect(day(10, 31), findsOneWidget);
    expect(day(11, 28), findsNothing);
    await tester.tap(day(10, 31));
    await tester.pump();
    await tester.scrollUntilVisible(find.text('10월 31일에는 이용 기록이 없어요.'), 110);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('최근 7일이 두 달에 걸쳐 있어도 한 줄에서 기간을 선택한다', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: UsageCalendarPage(
          days: demoUsageDays,
          from: DateTime.utc(2026, 11, 26),
          through: DateTime.utc(2026, 12, 2),
          sourceLabel: '실사용 기록',
        ),
      ),
    );
    expect(day(11, 25), findsNothing);
    expect(day(11, 26), findsOneWidget);
    expect(day(12, 2), findsOneWidget);
    expect(find.byTooltip('이전 달'), findsNothing);

    await tester.tap(find.text('기간 선택'));
    await tester.pumpAndSettle();
    await tester.tap(day(11, 28));
    await tester.pumpAndSettle();
    await tester.tap(day(12, 1));
    await tester.pumpAndSettle();
    expect(find.text('11월 28일 ~ 12월 1일'), findsOneWidget);
    expect(find.text('기록된 이용시간 2시간 · 1/4일 기록'), findsOneWidget);
  });
}
