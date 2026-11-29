import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icare_home/features/auth/android_auth_gate.dart';
import 'package:icare_home/features/auth/auth_page.dart';
import 'package:icare_home/features/auth/auth_read_along.dart';
import 'package:icare_home/main.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets('앱이 로그인 폼으로 열리고 입력값으로 로그인 시안을 진행한다', (tester) async {
    _setViewport(tester, const Size(390, 844));
    await tester.pumpWidget(const IcareApp(designPreview: false));
    await tester.pumpAndSettle();

    expect(find.byType(AuthPage), findsOneWidget);
    expect(find.byType(AuthReadAlong), findsOneWidget);
    expect(find.text('아이케어'), findsNothing);
    expect(find.byTooltip('멘트 애니메이션 다시 보기'), findsNothing);
    expect(find.byType(EditableText), findsNWidgets(2));

    await _tap(tester, '로그인');
    expect(find.text('로그인 화면을 확인했어요'), findsNothing);

    final fields = find.byType(EditableText);
    await tester.enterText(fields.at(0), 'parent@example.com');
    await tester.enterText(fields.at(1), 'Icare!2026');
    await _tap(tester, '로그인');
    expect(find.text('로그인 화면을 확인했어요'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('첫 멘트가 단어별로 바뀌고 키보드를 닫으면 처음부터 이어진다', (tester) async {
    _setViewport(tester, const Size(390, 844));
    await _openAuthPage(tester);
    final resting = _headlineColors(tester);
    expect(resting.toSet(), hasLength(1));

    await tester.pump(const Duration(seconds: 2));
    expect(_headlineColors(tester), resting);
    await tester.pump(const Duration(milliseconds: 400));
    final reading = _headlineColors(tester);
    expect(reading[0], isNot(reading[1]));
    expect(reading[1], reading[2]);
    await tester.pump(const Duration(milliseconds: 450));
    expect(_headlineColors(tester)[0], resting[0]);
    expect(_headlineColors(tester)[1], reading[0]);

    tester.view.viewInsets = const FakeViewPadding(bottom: 240);
    await tester.pump();
    expect(_headlineColors(tester), resting);
    tester.view.resetViewInsets();
    await tester.pump();
    expect(_headlineColors(tester), reading);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(_headlineColors(tester), resting);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(_headlineColors(tester), reading);
    await tester.pumpAndSettle();
  });

  testWidgets('이메일 확인과 비밀번호 생성 사이를 돌아가도 가입 상태를 유지한다', (tester) async {
    _setViewport(tester, const Size(390, 844));
    await _openAuthPage(tester);

    await _tap(tester, '회원가입');
    expect(find.text('이메일로 시작해요'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'parent@example.com');
    await _tap(tester, '인증 코드 받기');
    expect(find.text('이메일을 확인해요'), findsOneWidget);
    expect(find.textContaining('parent@example.com'), findsOneWidget);

    final code = find.byType(EditableText);
    expect(code, findsOneWidget);
    await tester.enterText(code, '111111');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('인증 완료'), findsNothing);
    expect(find.text('비밀번호 만들기'), findsNothing);

    await _tap(tester, '예시 코드 482916 입력');
    expect(tester.widget<EditableText>(code).controller.text, '482916');
    await _tap(tester, '인증 확인');
    expect(find.text('인증 완료'), findsOneWidget);
    await _tap(tester, '비밀번호 만들기');

    expect(find.text('비밀번호를 만들어요'), findsOneWidget);
    final password = find.byType(EditableText);
    await tester.enterText(password, 'short');
    await _tap(tester, '회원가입 완료');
    expect(find.text('가입 흐름을 완료했어요'), findsNothing);

    await tester.enterText(password, 'Icare!2026');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('뒤로'));
    await tester.pumpAndSettle();
    expect(find.text('인증 완료'), findsOneWidget);
    await _tap(tester, '비밀번호 만들기');
    expect(tester.widget<EditableText>(password).controller.text, 'Icare!2026');

    await _tap(tester, '회원가입 완료');
    expect(find.text('가입 흐름을 완료했어요'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('좁은 화면의 큰 글자와 동작 줄이기에서도 인증까지 진행한다', (tester) async {
    _setViewport(tester, const Size(320, 640));
    await _openAuthPage(
      tester,
      textScaler: const TextScaler.linear(2),
      disableAnimations: true,
    );

    expect(find.byType(AuthReadAlong), findsOneWidget);
    final resting = _headlineColors(tester);
    expect(resting.toSet(), hasLength(1));
    await tester.pump(const Duration(seconds: 5));
    expect(_headlineColors(tester), resting);
    await _tap(tester, '회원가입');
    await _tap(tester, '예시 이메일 입력');
    await _tap(tester, '인증 코드 받기');
    expect(find.text('이메일을 확인해요'), findsOneWidget);

    await _tap(tester, '예시 코드 482916 입력');
    await _tap(tester, '인증 확인');
    expect(find.text('인증 완료'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('실제 가입은 메일 인증과 로그인 세션을 사용한다', (tester) async {
    _setViewport(tester, const Size(390, 844));
    const email = 'parent@example.com';
    const password = 'Icare!2026';
    const redirect = 'kr.icare.icare-home://auth-confirmed';
    final user = {
      'id': '00000000-0000-4000-8000-000000000001',
      'email': email,
      'app_metadata': {'role': 'user'},
      'user_metadata': <String, Object>{},
      'aud': 'authenticated',
      'created_at': '2026-11-29T00:00:00Z',
    };
    final session = {
      'user': user,
      'access_token': 'access-token',
      'refresh_token': 'refresh-token',
      'token_type': 'bearer',
      'expires_in': 3600,
    };
    var signups = 0;
    var resends = 0;
    var confirmed = false;
    final auth = GoTrueClient(
      url: 'https://auth.example.com',
      asyncStorage: _TestAuthStorage(),
      autoRefreshToken: false,
      httpClient: MockClient((request) async {
        http.Response json(Map<String, Object> body, [int status = 200]) =>
            http.Response(
              jsonEncode(body),
              status,
              headers: {'content-type': 'application/json'},
            );

        switch (request.url.path) {
          case '/signup':
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            expect(request.url.queryParameters['redirect_to'], redirect);
            expect(body['email'], email);
            expect(body['password'], password);
            expect(body['code_challenge'], isNotEmpty);
            signups++;
            return signups == 1
                ? json({
                    'msg': 'email not authorized',
                    'error_code': 'email_address_not_authorized',
                  }, 400)
                : json(user);
          case '/resend':
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            expect(request.url.queryParameters['redirect_to'], redirect);
            expect(body['email'], email);
            expect(body['type'], 'signup');
            resends++;
            return json({});
          case '/token':
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            if (request.url.queryParameters['grant_type'] == 'pkce') {
              expect(body['auth_code'], 'signup-code');
              expect(body['code_verifier'], isNotEmpty);
              confirmed = true;
              return json(session);
            }
            expect(body['email'], email);
            expect(body['password'], password);
            return confirmed
                ? json(session)
                : json({
                    'msg': 'email not confirmed',
                    'error_code': 'email_not_confirmed',
                  }, 400);
          case '/logout':
            return http.Response('', 204);
          default:
            throw StateError('Unexpected auth request: ${request.url.path}');
        }
      }),
    );
    addTearDown(auth.dispose);
    await _openAuthPage(tester, home: AndroidAuthGate(auth: auth));

    await _tap(tester, '회원가입');
    expect(find.text('예시 이메일 입력'), findsNothing);
    await tester.enterText(find.byType(EditableText), email);
    await _tap(tester, '다음');
    await tester.enterText(find.byType(EditableText), password);
    await _tap(tester, '인증 메일 받기');
    expect(find.textContaining('프로젝트 팀에 등록된 이메일'), findsOneWidget);
    expect(find.text('이메일을 확인해요'), findsNothing);

    await _tap(tester, '인증 메일 받기');
    expect(signups, 2);
    expect(find.text('이메일을 확인해요'), findsOneWidget);
    expect(find.byType(EditableText), findsNothing);
    await _tap(tester, '인증 메일 다시 보내기');
    expect(resends, 1);
    await _tap(tester, '로그인으로 돌아가기');
    var fields = find.byType(EditableText);
    expect(tester.widget<EditableText>(fields.at(0)).controller.text, email);
    await tester.enterText(fields.at(1), password);
    await _tap(tester, '로그인');
    expect(find.textContaining('이메일 인증을 완료한 뒤'), findsOneWidget);

    final callback = Uri.parse('$redirect?code=signup-code');
    expect(AndroidAuthGate.isSignupCallback(callback), isTrue);
    expect(
      AndroidAuthGate.isSignupCallback(Uri.parse('$redirect#access_token=x')),
      isFalse,
    );
    await auth.getSessionFromUrl(callback);
    await tester.pumpAndSettle();
    expect(find.text('일반 사용자'), findsOneWidget);
    await _tap(tester, '로그아웃');

    fields = find.byType(EditableText);
    await tester.enterText(fields.at(0), email);
    await tester.enterText(fields.at(1), password);
    await _tap(tester, '로그인');
    expect(find.text('일반 사용자'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _TestAuthStorage implements GotrueAsyncStorage {
  final _values = <String, String>{};

  @override
  Future<String?> getItem({required String key}) async => _values[key];

  @override
  Future<void> removeItem({required String key}) async => _values.remove(key);

  @override
  Future<void> setItem({required String key, required String value}) async {
    _values[key] = value;
  }
}

List<Color?> _headlineColors(WidgetTester tester) {
  final headline = tester.widget<Text>(
    find.descendant(
      of: find.byType(AuthReadAlong),
      matching: find.byType(Text),
    ),
  );
  return (headline.textSpan! as TextSpan).children!
      .whereType<TextSpan>()
      .where((span) => span.style != null)
      .map((span) => span.style!.color)
      .toList();
}

void _setViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> _openAuthPage(
  WidgetTester tester, {
  TextScaler textScaler = TextScaler.noScaling,
  bool disableAnimations = false,
  Widget home = const AuthPage(),
}) async {
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('ko'),
      supportedLocales: const [Locale('ko')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: textScaler,
          disableAnimations: disableAnimations,
        ),
        child: child!,
      ),
      home: home,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String label) async {
  final target = find.text(label);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}
