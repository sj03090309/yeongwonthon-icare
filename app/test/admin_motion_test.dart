import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:icare_home/features/admin/api.dart';
import 'package:icare_home/features/admin/ui.dart';
import 'package:icare_home/features/admin/worklist.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final reduced in [false, true]) {
    testWidgets('탭 선택 표시가 ${reduced ? '즉시' : '애니메이션으로'} 이동한다', (tester) async {
      var index = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: Center(
                child: SizedBox(
                  width: 300,
                  child: StatefulBuilder(
                    builder: (context, update) => SlidingSegments(
                      const ['운영 현황', '회원 관리', '신고 처리'],
                      index,
                      (next) => update(() => index = next),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final pill = find.descendant(
        of: find.byType(FractionallySizedBox),
        matching: find.byType(DecoratedBox),
      );
      final start = tester.getTopLeft(pill).dx;
      final end = start + 2 * tester.getSize(pill).width;
      await tester.tap(find.text('신고 처리'));
      await tester.pump();
      if (!reduced) {
        await tester.pump(const Duration(milliseconds: 75));
        final halfway = tester.getTopLeft(pill).dx;
        expect(halfway, greaterThan(start));
        expect(halfway, lessThan(end));
        await tester.pumpAndSettle();
      }
      expect(tester.getTopLeft(pill).dx, closeTo(end, .1));
    });
  }

  testWidgets('조치 저장은 중복 제출을 막고, 실패하면 사유를 보존하고, 성공한 뒤 체크를 표시한다', (
    tester,
  ) async {
    final replies = [Completer<void>(), Completer<void>()];
    final submitted = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => ReasonDialog(
                  name: '게시 유지',
                  target: '테스트 원문',
                  description: '신고 검토',
                  risk: false,
                  onSave: (reason) {
                    submitted.add(reason);
                    return replies[submitted.length - 1].future;
                  },
                ),
              ),
              child: const Text('신고 검토'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('신고 검토'));
    await tester.pumpAndSettle();
    final confirm = find.byType(FilledButton);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.enterText(find.byType(TextField), '원문 확인');
    await tester.pump();
    await tester.tap(confirm);
    await tester.pump();
    expect(find.text('저장 중'), findsOneWidget);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    expect(find.text('저장 완료'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byType(ReasonDialog), findsOneWidget);

    replies[0].completeError(const ApiFailure(503, '잠시 후 다시 시도해 주세요.'));
    await tester.pumpAndSettle();
    expect(find.text('잠시 후 다시 시도해 주세요.'), findsOneWidget);
    expect(find.text('원문 확인'), findsOneWidget);
    await tester.tap(confirm);
    await tester.pump();
    replies[1].complete();
    await tester.pump();
    expect(find.text('저장 완료'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(submitted, ['원문 확인', '원문 확인']);
    await tester.pump(const Duration(milliseconds: 850));
    await tester.pumpAndSettle();
    expect(find.byType(ReasonDialog), findsNothing);
  });
}
