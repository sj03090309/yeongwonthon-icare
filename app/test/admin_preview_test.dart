import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icare_home/features/admin/api.dart';

void main() {
  final base = Uri.parse('http://localhost:8811');
  http.Response json(int status, Map<String, dynamic> value) =>
      http.Response.bytes(utf8.encode(jsonEncode(value)), status);
  test('주소만 열면 시연 세션이 준비되고 동시에 만료된 요청은 세션 하나로 복구한다', () async {
    var opens = 0, rejected = 0;
    final expired = Completer<void>();
    final client = MockClient((r) async {
      switch (r.url.path) {
        case '/v1/admin/session':
          return json(200, {'demo': true, 'authenticated': false});
        case '/v1/admin/demo-session':
          expect(r.method, 'POST');
          expect(r.headers['x-icare-request'], 'console');
          opens++;
          return json(200, {
            'authenticated': true,
            'operator': '시연 운영자',
            'demo': true,
          });
        default:
          if (opens == 1) {
            if (++rejected == 2) expired.complete();
            await expired.future;
            return json(401, {'error': '세션 만료'});
          }
          return json(200, {'ok': true});
      }
    });
    final api = ConsoleApi(client: client, origin: base);
    addTearDown(client.close);
    expect((await api.openWorkspace())['operator'], '시연 운영자');
    final pages = await Future.wait([api.call('overview'), api.call('users')]);
    expect(pages.every((p) => p['ok'] == true), isTrue);
    expect(opens, 2);
  });
  test('운영 서버의 인증 거부는 시연 자격으로 다시 시도하지 않는다', () async {
    final paths = <String>[];
    final client = MockClient((r) async {
      paths.add(r.url.path);
      return r.url.path.endsWith('/session')
          ? json(200, {'authenticated': false, 'demo': false})
          : json(401, {'error': '인증 필요'});
    });
    final api = ConsoleApi(client: client, origin: base);
    addTearDown(client.close);
    var expired = false;
    api.onExpired = () => expired = true;
    expect((await api.openWorkspace())['authenticated'], false);
    await expectLater(api.call('users'), throwsA(isA<ApiFailure>()));
    expect(expired, true);
    expect(paths, ['/v1/admin/session', '/v1/admin/users']);
  });

  test('HTML 인증 오류도 만료 처리하고 이전 세션의 늦은 응답은 무시한다', () async {
    final oldResponse = Completer<http.Response>();
    final requestStarted = Completer<void>();
    final client = MockClient((r) async {
      switch (r.url.path) {
        case '/v1/admin/session':
          return json(200, {'authenticated': true, 'operator': '운영자'});
        case '/v1/admin/login':
          return json(200, {'authenticated': true, 'operator': '운영자'});
        case '/v1/admin/users':
          requestStarted.complete();
          return oldResponse.future;
        default:
          return http.Response('<h1>Unauthorized</h1>', 401);
      }
    });
    addTearDown(client.close);
    final api = ConsoleApi(client: client, origin: base);
    var expirations = 0;
    api.onExpired = () => expirations++;
    await api.openWorkspace();
    final oldRequest = expectLater(
      api.call('users'),
      throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 401)),
    );
    await requestStarted.future;
    await expectLater(
      api.call('overview'),
      throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 401)),
    );
    expect(expirations, 1);
    await api.call('login', method: 'POST');
    oldResponse.complete(json(401, {'error': '이전 요청'}));
    await oldRequest;
    expect(expirations, 1);
  });

  test('객체가 아닌 성공 응답은 읽을 수 없는 응답으로 처리한다', () async {
    final client = MockClient((r) async => http.Response('[]', 200));
    addTearDown(client.close);
    final api = ConsoleApi(client: client, origin: base);
    await expectLater(
      api.call('overview'),
      throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 0)),
    );
  });
}
