import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icare_home/features/parent_home/community_connection.dart';
import 'package:icare_home/features/parent_home/parent_home.dart';
import 'package:icare_home/features/parent_home/session_store.dart';
import 'package:material_ui/material_ui.dart';

class MemoryStore implements SessionStore {
  String? value = jsonEncode({'token': 'saved', 'device': 'ab' * 32});
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String data) async => value = data;
  @override
  Future<void> clear() async => value = null;
}

void main() {
  testWidgets('iOS 보호자 화면은 보안 저장소에서 세션을 조회한다', (tester) async {
    const channel = MethodChannel(
      'plugins.it_nomads.com/flutter_secure_storage',
    );
    final reads = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'read');
      reads.add(call.arguments['key'] as String);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(const MaterialApp(home: ParentHome()));
    await tester.pumpAndSettle();

    const base = String.fromEnvironment(
      'ICARE_API_BASE_URL',
      defaultValue: 'http://127.0.0.1:8811',
    );
    final hash = sha256.convert(utf8.encode('$base#parent'));
    expect(reads, ['icare_session_$hash']);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  for (final status in [200, 401, 503]) {
    testWidgets('부모 화면 진입 시 저장된 세션을 검증한다 ($status)', (tester) async {
      final store = MemoryStore();
      var responseStatus = status;
      final connection = CommunityConnection(
        'https://example.test',
        sessionStore: store,
        client: MockClient((request) async {
          expect(request.headers['authorization'], 'Bearer saved');
          return http.Response(
            responseStatus == 200
                ? jsonEncode({'id': 'parent', 'role': 'parent', 'children': []})
                : '{}',
            responseStatus,
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(home: ParentHome(connection: connection)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      if (status == 200) {
        expect(connection.supportId, 'parent');
        expect(find.text('아직 연결된 자녀가 없어요.'), findsOneWidget);
      } else {
        expect(connection.supportId, isNull);
        final saved = jsonDecode(store.value!) as Map<String, dynamic>;
        expect(saved['token'], status == 401 ? isNull : 'saved');
        expect(saved['device'], 'ab' * 32);
        if (status == 401) {
          expect(find.text('내 정보에서 로그인'), findsOneWidget);
          expect(
            find.byWidgetPredicate(
              (widget) =>
                  widget is Text &&
                  (widget.semanticsLabel?.startsWith('로그인하면 연결한 자녀') ?? false),
            ),
            findsOneWidget,
          );
        } else {
          expect(find.text('연결된 계정을 확인하지 못했어요'), findsOneWidget);
          responseStatus = 200;
          await tester.tap(find.text('다시 불러오기'));
          await tester.pumpAndSettle();
          expect(connection.supportId, 'parent');
          expect(find.text('아직 연결된 자녀가 없어요.'), findsOneWidget);
        }
      }
    });
  }
}
