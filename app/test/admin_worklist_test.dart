import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icare_home/features/admin/api.dart';
import 'package:icare_home/features/admin/ui.dart';
import 'package:icare_home/features/admin/worklist.dart';
import 'package:material_ui/material_ui.dart';

const createdAt = 1795852800000;

http.Response response(Json body) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), 200);

ConsoleApi mockedApi(Future<http.Response> Function(http.Request) handler) =>
    ConsoleApi(
      client: MockClient(handler),
      origin: Uri.parse('http://localhost'),
    );

Json member(String id) => {
  'id': id,
  'role': 'parent',
  'createdAt': createdAt,
  'status': 'active',
  'revision': 0,
  'history': [],
};

void main() {
  testWidgets('검색 요청 중 이전 행을 숨기고, 좁은 화면에서 목록으로 돌아오면 검색값을 유지한다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final found = Completer<http.Response>();
    final api = mockedApi((request) async {
      final uri = request.url;
      if (uri.path.endsWith('/member-new')) {
        return response(member('member-new'));
      }
      if (uri.queryParameters['q'] == 'new') return found.future;
      return response({
        'items': [member('member-old')],
        'total': 1,
      });
    });
    addTearDown(api.client.close);
    String? selection;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, update) => Worklist(
              api: api,
              members: true,
              active: true,
              refresh: 0,
              version: 0,
              selection: selection,
              select: (id) => update(() => selection = id),
              changed: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('member-old'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'new');
    await tester.pump();
    expect(find.text('member-old'), findsNothing);
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('member-old'), findsNothing);

    found.complete(
      response({
        'items': [member('member-new')],
        'total': 1,
      }),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('member-new'));
    await tester.pumpAndSettle();
    expect(find.text('회원 상세'), findsOneWidget);
    await tester.tap(find.text('목록으로'));
    await tester.pumpAndSettle();
    expect(find.text('new'), findsOneWidget);
    expect(find.text('member-new'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('열린 신고를 다시 조회하는 동안 판단을 잠그고, 이미 숨겨진 콘텐츠에는 게시 유지가 없다', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1050, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final refreshed = Completer<http.Response>();
    final report = {
      'id': 'case-one',
      'postTitle': '신고된 게시글',
      'kind': 'comment',
      'source': 'synthetic',
      'status': 'pending',
      'createdAt': createdAt,
      'category': 'abuse',
      'reason': '신고 사유의 원문',
      'body': '댓글 원문',
      'hidden': 0,
      'history': [],
    };
    var detailRequests = 0;
    final api = mockedApi((request) async {
      if (request.url.path.endsWith('/case-one')) {
        detailRequests++;
        return detailRequests == 1 ? response(report) : refreshed.future;
      }
      return response({
        'items': [report],
        'total': 1,
      });
    });
    addTearDown(api.client.close);
    var refresh = 0;
    late VoidCallback refreshPage;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, update) {
              refreshPage = () => update(() => refresh++);
              return Worklist(
                api: api,
                members: false,
                active: true,
                refresh: refresh,
                version: 0,
                selection: 'case-one',
                select: (_) {},
                changed: () {},
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Act action(String label) =>
        tester.widget<Act>(find.widgetWithText(Act, label));
    expect(action('게시 유지').onTap, isNotNull);
    refreshPage();
    await tester.pump();
    expect(action('게시 유지').onTap, isNull);
    expect(action('콘텐츠 숨김').onTap, isNull);

    refreshed.complete(response({...report, 'hidden': 1}));
    await tester.pumpAndSettle();
    expect(find.text('게시 유지'), findsOneWidget); // Status filter only.
    expect(find.widgetWithText(Act, '게시 유지'), findsNothing);
    expect(action('콘텐츠 숨김').onTap, isNotNull);
    expect(find.text('신고 대상 또는 원래 게시글이 이미 숨겨졌습니다.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
