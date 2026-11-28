import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icare_home/features/admin/api.dart';
import 'package:icare_home/features/admin/overview.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('운영 집계 기간과 출처를 표시하고 오류 유형으로 요청만 좁힌다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1260, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final asOf = DateTime.utc(2026, 11, 29).millisecondsSinceEpoch;
    final periodStart = DateTime.utc(2026, 11, 22, 15).millisecondsSinceEpoch;
    final queries = <Map<String, String>>[];
    final upload = {'kind': 'upload', 'code': 'INTERNAL_ERROR', 'n': 1};
    final report = {'kind': 'report', 'code': 'MODEL_ERROR', 'n': 1};
    final client = MockClient((request) async {
      final query = request.url.queryParameters;
      queries.add(query);
      final errors = query['errorKind'] == 'upload'
          ? [upload]
          : [upload, report];
      return http.Response(
        jsonEncode({
          'asOf': asOf,
          'periodStart': periodStart,
          'pending': 0,
          'reviewQueue': [],
          'attempts': 1,
          'uploadErrors': 1,
          'uploadSuccesses': 0,
          'reportErrors': 1,
          'lastUpload': periodStart - 1000,
          'lastReport': null,
          'series': [],
          'completed': 0,
          'consentRevocations': 2,
          'limited': 0,
          'reportPending': 0,
          'insufficient': 0,
          'rules': 0,
          'members': 0,
          'parents': 0,
          'children': 0,
          'families': 0,
          'errorGroups': [upload, report],
          'matchingErrors': errors.length,
          'recentErrors': [
            for (final error in errors)
              {...error, 'atMs': asOf, 'requestId': "${error['kind']}-req"},
          ],
        }),
        200,
      );
    });
    addTearDown(client.close);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Overview(
            api: ConsoleApi(
              client: client,
              origin: Uri.parse('http://localhost'),
            ),
            demo: false,
            active: true,
            refresh: 0,
            version: 0,
            openMembers: () {},
            openCases: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('2026.11.23 ~ 2026.11.29 · 실기기 데이터'), findsWidgets);
    expect(find.text('기간 내 수신 없음'), findsOneWidget);
    expect(find.textContaining('2026.11.22 23:59 KST'), findsOneWidget);
    expect(find.text('기간 내 수집 동의 철회 2건 · 전체 출처'), findsOneWidget);

    await tester.tap(find.text('오류 상세 보기'));
    await tester.pumpAndSettle();
    expect(find.text('report-req'), findsOneWidget);
    await tester.tap(find.byTooltip('오류 유형 필터'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(PopupMenuItem<String>, '통계 전송 · 서버 처리 오류'),
    );
    await tester.pumpAndSettle();
    expect(queries.last['errorKind'], 'upload');
    expect(queries.last['errorCode'], 'INTERNAL_ERROR');
    expect(find.text('report-req'), findsNothing);
    expect(find.text('upload-req'), findsOneWidget);
    expect(find.textContaining('리포트 생성 · 모델 응답 실패'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
