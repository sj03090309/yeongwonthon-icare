import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icare_home/features/parent_home/community_connection.dart';
import 'package:icare_home/features/parent_home/recovery_notice.dart';
import 'package:icare_home/features/parent_home/request_failure.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('연결 오류와 서버 오류를 구분하고 복구될 때까지 한 번씩 다시 읽는다', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    var reads = 0;
    final retry = Completer<http.Response>();
    final api = CommunityConnection(
      'https://example.test',
      client: MockClient((request) async {
        switch (request.url.path) {
          case '/v1/sessions/demo':
            return _response({
              'token': 'session',
              'user': {'id': 'parent'},
            });
          case '/v1/posts':
            reads++;
            return switch (reads) {
              1 => throw http.ClientException('private transport detail'),
              2 => await retry.future,
              3 => _response({
                'posts': [
                  {'id': '1', 'title': '주말 가족 산책', 'authorAlias': '보호자'},
                ],
              }),
              _ => fail('예상하지 않은 게시글 재요청 $reads'),
            };
          default:
            fail('예상하지 않은 경로 ${request.url.path}');
        }
      }),
    );
    addTearDown(api.dispose);
    await api.signIn('code');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ConnectedCommunity(
            connection: api,
            supportId: api.supportId,
            visible: true,
            openAccount: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('연결이 원활하지 않아요'), findsOneWidget);
    expect(find.text('Wi-Fi 또는 모바일 데이터를 확인해 주세요.'), findsOneWidget);
    expect(find.textContaining('private transport detail'), findsNothing);

    final retryAction = find.text('다시 불러오기');
    await tester.ensureVisible(retryAction);
    final retryCenter = tester.getCenter(retryAction);
    await tester.tapAt(retryCenter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('다시 불러오는 중…'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    await tester.tapAt(retryCenter);
    await tester.pump();
    expect(reads, 2);

    retry.complete(_response({'error': 'private server detail'}, status: 503));
    await tester.pumpAndSettle();
    expect(find.text('게시글을 불러오지 못했어요'), findsOneWidget);
    expect(find.text('연결이 원활하지 않아요'), findsNothing);
    expect(find.textContaining('private server detail'), findsNothing);

    await tester.tap(retryAction);
    await tester.pumpAndSettle();
    expect(reads, 3);
    expect(find.text('주말 가족 산책'), findsOneWidget);
    expect(find.text('게시글을 불러오지 못했어요'), findsNothing);
  });

  testWidgets('Android 외 플랫폼에서는 커뮤니티 오류의 기존 안내와 버튼을 표시한다', (tester) async {
    final api = CommunityConnection(
      'https://example.test',
      client: MockClient(
        (request) async => switch (request.url.path) {
          '/v1/sessions/demo' => _response({
            'token': 'session',
            'user': {'id': 'parent'},
          }),
          '/v1/posts' => _response({}, status: 503),
          _ => fail('예상하지 않은 경로 ${request.url.path}'),
        },
      ),
    );
    addTearDown(api.dispose);
    await api.signIn('code');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ConnectedCommunity(
            connection: api,
            supportId: api.supportId,
            visible: true,
            openAccount: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('요청을 처리하지 못했어요. 다시 시도해 주세요.'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '다시 불러오기'), findsOneWidget);
    expect(find.byType(RecoveryNotice), findsNothing);
  }, variant: const TargetPlatformVariant({TargetPlatform.linux}));

  testWidgets('좁은 화면에서도 큰 글자와 동작 줄이기 설정을 적용한다', (tester) async {
    tester.view.physicalSize = const Size(300, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final retry = Completer<void>();

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(2),
            disableAnimations: true,
          ),
          child: child!,
        ),
        home: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              RecoveryNotice(
                kind: RecoveryKind.connection,
                title: '연결이 원활하지 않아요',
                message: 'Wi-Fi 또는 모바일 데이터를 확인해 주세요.',
                onRetry: () => retry.future,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('다시 불러오기'));
    await tester.pumpAndSettle();

    expect(find.text('다시 불러오는 중…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tester.takeException(), isNull);
    retry.complete();
    await tester.pumpAndSettle();
    expect(find.text('다시 불러오기'), findsOneWidget);
  });
}

http.Response _response(Map<String, Object?> body, {int status = 200}) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status);
