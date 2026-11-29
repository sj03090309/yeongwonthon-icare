import 'dart:ui' show SemanticsRole, Tristate;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icare_home/features/parent_home/community_post_page.dart';
import 'package:icare_home/features/settings/theme_preferences.dart';
import 'package:icare_home/main.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

Finder tabWithLabel(String label) => find.byWidgetPredicate(
  (widget) =>
      widget is Semantics &&
      widget.properties.role == SemanticsRole.tab &&
      widget.properties.label == label,
);

Finder readingTextContaining(String text) => find.byWidgetPredicate(
  (widget) =>
      widget is Text && (widget.semanticsLabel?.contains(text) ?? false),
);

void main() {
  testWidgets('내 정보 설정에서 시스템 밝기를 따르고 직접 고른 화면 모드를 저장한다', (tester) async {
    final previousStore = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = previousStore);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    await tester.pumpWidget(const IcareApp(designPreview: true));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.text('하린의 오늘'))).brightness,
      Brightness.dark,
    );
    await tester.tapAt(tester.getCenter(tabWithLabel('내 정보')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('설정'));
    await tester.pumpAndSettle();

    final heading = find.text('화면 모드');
    Brightness brightness() => Theme.of(tester.element(heading)).brightness;
    expect(brightness(), Brightness.dark);
    await tester.tap(find.text('라이트 모드'));
    await tester.pumpAndSettle();
    expect(brightness(), Brightness.light);
    expect(await ThemePreferences.loadMode(), ThemeMode.light);

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.tap(find.text('다크 모드'));
    await tester.pumpAndSettle();
    expect(brightness(), Brightness.dark);
    expect(await ThemePreferences.loadMode(), ThemeMode.dark);

    await tester.tap(find.text('시스템 설정'));
    await tester.pumpAndSettle();
    expect(brightness(), Brightness.light);
    expect(await ThemePreferences.loadMode(), ThemeMode.system);
  });

  testWidgets('유리 탭 바에서 누르거나 끌면 해당 탭 하나만 선택된다', (tester) async {
    tester.view.physicalSize = const Size(390, 724);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const IcareApp(designPreview: true));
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
    await tester.pump();
    final fade = find
        .ancestor(
          of: find.text('이틀간의 이용 기록'),
          matching: find.byType(FadeTransition),
        )
        .first;
    expect(tester.widget<FadeTransition>(fade).opacity.value, lessThan(1));
    await tester.pumpAndSettle();
    expect(tester.widget<FadeTransition>(fade).opacity.value, 1);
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
    await tester.pumpWidget(const IcareApp(designPreview: true));
    await tester.pumpAndSettle();
    final game = find.text('마인크래프트');
    final question = readingTextContaining('어떤 걸 만들어 보고 싶어?');
    final bar = tester.getRect(tabWithLabel('홈'));
    expect(bar.bottom, lessThanOrEqualTo(546));
    await Scrollable.ensureVisible(tester.element(game));
    await tester.pumpAndSettle();
    await tester.tap(game);
    await tester.pump();
    expect(find.text('오늘 90분'), findsOneWidget);
    await tester.drag(find.byType(ListView).first, const Offset(0, -1100));
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(question).dy, lessThan(bar.top));
    expect(question, findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    await tester.tapAt(tester.getCenter(tabWithLabel('분석')));
    await tester.pump();
    final fade = find
        .ancestor(
          of: find.text('이틀간의 이용 기록'),
          matching: find.byType(FadeTransition),
        )
        .first;
    expect(tester.widget<FadeTransition>(fade).opacity.value, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('다른 탭에서 돌아와도 홈에서 보던 스크롤 위치가 유지된다', (tester) async {
    tester.view.physicalSize = const Size(360, 430);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const IcareApp(designPreview: true));
    await tester.pumpAndSettle();

    double offset() => tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .pixels;
    await tester.tap(find.text('마인크래프트'));
    await tester.pumpAndSettle();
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

  testWidgets('질문은 홈에 한 번만 표시하고 관심사 상세와 분석에서 이용 기록을 본다', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const IcareApp(designPreview: true));
    await tester.pumpAndSettle();

    expect(find.byTooltip('디자인 변경'), findsNothing);
    expect(find.text('아이케어'), findsNothing);
    expect(find.text('사용관리'), findsNothing);
    expect(find.text('오늘 2시간'), findsNothing);
    expect(find.textContaining('평소와 비교할 기록'), findsNothing);
    expect(
      tester.getTopLeft(find.text('요즘 관심사')).dy,
      lessThan(tester.getTopLeft(find.text('오늘 건넬 질문')).dy),
    );
    final theme = Theme.of(tester.element(find.text('하린의 오늘')));
    expect(theme.textTheme.bodyMedium!.fontFamily, 'Pretendard');

    final game = find.text('마인크래프트');
    final video = find.text('영상 콘텐츠');
    final question = readingTextContaining('어떤 걸 만들어 보고 싶어?');
    expect(question, findsOneWidget);
    expect(find.text('추천 근거 보기'), findsNothing);
    final gameY = tester.getTopLeft(game).dy;
    final videoY = tester.getTopLeft(video).dy;
    final semantics = find.ancestor(
      of: game,
      matching: find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.expanded != null,
      ),
    );
    expect(tester.widget<Semantics>(semantics).properties.expanded, isFalse);

    await tester.tap(game);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    final movingY = tester.getTopLeft(video).dy;
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(game).dy, gameY);
    expect(movingY, greaterThan(videoY));
    expect(movingY, lessThan(tester.getTopLeft(video).dy));
    expect(tester.widget<Semantics>(semantics).properties.expanded, isTrue);
    expect(find.text('어제 60분'), findsOneWidget);
    expect(find.text('오늘 90분'), findsOneWidget);
    expect(find.text('함께할 활동'), findsNothing);
    expect(question, findsOneWidget);
    expect(
      tester.getTopLeft(find.text('오늘 건넬 질문')).dy,
      greaterThan(tester.getBottomLeft(video).dy),
    );
    expect(find.byType(BottomSheet), findsNothing);

    await tester.tap(game);
    await tester.pumpAndSettle();
    expect(find.text('어제 60분'), findsNothing);
    expect(tester.getTopLeft(video).dy, videoY);
    expect(question, findsOneWidget);
    await tester.tap(video);
    await tester.pumpAndSettle();
    expect(find.text('오늘 30분'), findsOneWidget);
    expect(find.text('어제 0분'), findsNothing);
    expect(find.byType(BottomSheet), findsNothing);
    await tester.tap(video);
    await tester.pumpAndSettle();
    expect(find.text('오늘 30분'), findsNothing);

    await tester.tapAt(tester.getCenter(tabWithLabel('분석')));
    await tester.pumpAndSettle();
    expect(find.text('이틀간의 이용 기록'), findsOneWidget);
    expect(find.text('오늘 2시간'), findsNothing);
    expect(find.textContaining('평소와 비교할 기록'), findsNothing);
    expect(find.text('사용관리'), findsNothing);
    await tester.tap(find.text('이틀간의 이용 기록'));
    await tester.pumpAndSettle();
    expect(find.text('날짜별 이용 기록'), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('기록된 이용시간 2시간'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('이틀간의 이용 기록'), findsOneWidget);
    expect(find.text('마인크래프트'), findsNothing);
    await tester.tapAt(tester.getCenter(tabWithLabel('홈')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('마인크래프트'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('대화와 활동 보기'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.textContaining('어제 60분, 오늘 90분'), findsOneWidget);
    expect(find.text('함께할 활동'), findsOneWidget);
    expect(question, findsOneWidget);
    await tester.tap(find.byTooltip('닫기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('마인크래프트'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('영상 콘텐츠'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('대화와 활동 보기'));
    await tester.pumpAndSettle();
    expect(find.text('요즘 같이 보고 싶은 영상이 있어?'), findsOneWidget);
  });

  testWidgets('큰 글씨로 커뮤니티 글 전체 화면에 들어가고 같은 목록으로 돌아온다', (tester) async {
    tester.view.physicalSize = const Size(360, 650);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(const IcareApp(designPreview: true));
    await tester.pumpAndSettle();

    await tester.tapAt(tester.getCenter(tabWithLabel('커뮤니티')));
    await tester.pumpAndSettle();
    for (final systemBack in [true, false]) {
      await tester.tap(find.text(CommunityPostPage.exampleTitle));
      await tester.pumpAndSettle();
      expect(
        ModalRoute.of(
          tester.element(find.text(CommunityPostPage.exampleTitle)),
        ),
        isA<PageRoute<void>>(),
      );
      expect(find.byType(BottomSheet), findsNothing);
      expect(tabWithLabel('커뮤니티'), findsNothing);
      expect(readingTextContaining('종이에 그린 블록을 오려'), findsOneWidget);
      expect(tester.takeException(), isNull);

      if (systemBack) {
        await tester.binding.handlePopRoute();
      } else {
        await tester.tap(find.byType(BackButton));
      }
      await tester.pumpAndSettle();
      expect(find.text(CommunityPostPage.exampleTitle), findsOneWidget);
      expect(
        tester
            .getSemantics(tabWithLabel('커뮤니티'))
            .getSemanticsData()
            .flagsCollection
            .isSelected,
        Tristate.isTrue,
      );
    }
  });
}
