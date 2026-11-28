import 'dart:ui' show SemanticsRole, Tristate;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icare_home/features/parent_home/design.dart';
import 'package:icare_home/main.dart';

Finder tabWithLabel(String label) => find.byWidgetPredicate(
  (widget) =>
      widget is Semantics &&
      widget.properties.role == SemanticsRole.tab &&
      widget.properties.label == label,
);

void main() {
  testWidgets('유리 탭 바에서 누르거나 끌면 해당 탭 하나만 선택된다', (tester) async {
    tester.view.physicalSize = const Size(390, 724);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const IcareStudy());
    await tester.pumpAndSettle();

    void expectSelected(String active) {
      for (final label in ['홈', '분석', '커뮤니티', '내 정보']) {
        final data = tester
            .getSemantics(tabWithLabel(label))
            .getSemanticsData();
        expect(data.role, SemanticsRole.tab);
        expect(
          data.flagsCollection.isSelected,
          label == active ? Tristate.isTrue : Tristate.isFalse,
        );
        expect(
          tester.getSize(tabWithLabel(label)).shortestSide,
          greaterThanOrEqualTo(48),
        );
      }
    }

    expectSelected('홈');
    await tester.tapAt(tester.getCenter(tabWithLabel('분석')));
    await tester.pumpAndSettle();
    expectSelected('분석');
    final start = tester.getCenter(tabWithLabel('분석'));
    final end = tester.getCenter(tabWithLabel('내 정보'));
    await tester.timedDragFrom(
      start,
      end - start,
      const Duration(milliseconds: 420),
    );
    await tester.pumpAndSettle();
    expectSelected('내 정보');
    expect(find.text('가족'), findsOneWidget);
  });

  testWidgets('큰 글씨와 하단 제스처 영역에서도 마지막 항목과 네 탭에 닿는다', (tester) async {
    tester.view.physicalSize = const Size(360, 570);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(bottom: 24);
    tester.view.viewPadding = const FakeViewPadding(bottom: 24);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(
          disableAnimations: true,
          highContrast: true,
        );
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(
      const IcareStudy(initialDesign: HomeDesign.records),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -1100));
    await tester.pumpAndSettle();
    final bar = tester.getRect(tabWithLabel('홈'));
    expect(bar.bottom, lessThanOrEqualTo(546));
    expect(tester.getBottomLeft(find.text('사용관리')).dy, lessThan(bar.top));
    await tester.tap(find.text('사용관리'));
    await tester.pumpAndSettle();
    expect(find.text('오늘 사용 2시간'), findsOneWidget);
  });

  testWidgets('다른 탭에서 돌아와도 홈에서 보던 스크롤 위치가 유지된다', (tester) async {
    tester.view.physicalSize = const Size(360, 530);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const IcareStudy(initialDesign: HomeDesign.records),
    );
    await tester.pumpAndSettle();

    double offset() => tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .pixels;
    await tester.drag(find.byType(ListView).first, const Offset(0, -150));
    await tester.pumpAndSettle();
    final homeOffset = offset();
    expect(homeOffset, greaterThan(0));
    await tester.tapAt(tester.getCenter(tabWithLabel('분석')));
    await tester.pumpAndSettle();
    expect(offset(), 0);
    await tester.tapAt(tester.getCenter(tabWithLabel('홈')));
    await tester.pumpAndSettle();
    expect(offset(), closeTo(homeOffset, 0.01));
  });

  for (final design in HomeDesign.values) {
    testWidgets('${design.code} 홈에서 같은 질문, 근거와 사용관리를 확인한다', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(IcareStudy(initialDesign: design));
      await tester.pumpAndSettle();
      expect(find.text('아이케어'), findsNothing);
      expect(
        find.text(Topic.game.question.replaceFirst(' ', '\n')),
        findsOneWidget,
      );
      await tester.tap(find.text('추천 근거 보기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('어제 60분, 오늘 90분'), findsOneWidget);
      await tester.tap(find.byTooltip('닫기'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('사용관리'),
        170,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('사용관리'));
      await tester.pumpAndSettle();
      expect(find.text('오늘 사용 2시간'), findsOneWidget);
    });
    testWidgets('${design.code} 360dp에서 글자를 두 배로 키워도 스크롤할 수 있다', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(IcareStudy(initialDesign: design));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('사용관리'),
        170,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
