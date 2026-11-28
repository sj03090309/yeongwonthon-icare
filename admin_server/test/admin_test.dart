import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:icare_admin_server/api.dart';
import 'package:icare_admin_server/demo.dart';
import 'package:icare_admin_server/store.dart';
import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

void main() {
  const schema = '../server/internal/api/schema.sql';
  late Store store;
  late AdminApi api;
  late Directory tmp;
  late String dbPath;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('icare-console-test-');
    dbPath = '${tmp.path}/db.sqlite3';
    store = Store(dbPath, schema);
    api = AdminApi(
      store,
      mode: ConsoleMode.live,
      username: 'operator',
      password: 'test-only-value',
    );
  });
  tearDown(() {
    store.db.close();
    tmp.deleteSync(recursive: true);
  });
  Future<Response> req(
    String method,
    String path, {
    Json? body,
    String? cookie,
    String? origin,
    Map<String, String> extra = const {},
  }) {
    return api.handle(
      Request(
        method,
        Uri.parse('http://localhost/v1/admin/$path'),
        headers: {
          'x-icare-request': 'console',
          'content-type': 'application/json',
          if (cookie != null) 'cookie': cookie,
          if (origin != null) 'origin': origin,
          ...extra,
        },
        body: body == null ? null : jsonEncode(body),
      ),
    );
  }

  Future<String> login() async {
    final r = await req(
      'POST',
      'login',
      body: {'username': 'operator', 'password': 'test-only-value'},
    );
    expect(r.statusCode, 200);
    return r.headers['set-cookie']!.split(';').first;
  }

  Future<Json> payload(Response r) async =>
      jsonDecode(await r.readAsString()) as Json;
  test('운영자 세션, 출처, 만료와 로그아웃이 모든 운영 경로에 적용된다', () async {
    configureDataMode(store, ConsoleMode.live);
    expect((await req('POST', 'demo-session', body: {})).statusCode, 404);
    for (final path in [
      'overview',
      'users',
      'moderation',
      'billing/overview',
    ]) {
      expect(
        (await req(
          'GET',
          path,
          extra: {'authorization': 'Bearer mobile-session'},
        )).statusCode,
        401,
      );
    }
    expect(
      (await req(
        'POST',
        'login',
        body: {'username': 'operator', 'password': 'wrong'},
      )).statusCode,
      401,
    );
    final cookie = await login();
    expect((await req('GET', 'overview', cookie: cookie)).statusCode, 200);
    expect(
      (await req(
        'POST',
        'logout',
        cookie: cookie,
        origin: 'https://example.invalid',
        body: {},
      )).statusCode,
      403,
    );
    expect(
      (await req('POST', 'logout', cookie: cookie, body: {})).statusCode,
      200,
    );
    expect((await req('GET', 'users', cookie: cookie)).statusCode, 401);
    final next = await login();
    store.db.execute('UPDATE admin_sessions SET expires_ms=0');
    expect((await req('GET', 'moderation', cookie: next)).statusCode, 401);
  });
  test('구독 집계는 정상 보호자의 현재 등급만 월 환산액으로 표시한다', () async {
    const now = '2026-11-29T00:00:00Z';
    for (final id in [
      'default',
      'basic',
      'first-blue',
      'second-blue',
      'gold',
      'suspended',
      'child',
    ]) {
      store.db.execute('INSERT INTO users VALUES(?,?,?)', [
        id,
        id == 'child' ? 'child' : 'parent',
        now,
      ]);
    }
    for (final (id, plan) in [
      ('basic', 'basic'),
      ('first-blue', 'blue'),
      ('second-blue', 'blue'),
      ('gold', 'gold'),
      ('suspended', 'gold'),
      ('child', 'blue'),
    ]) {
      store.db.execute(
        'INSERT INTO subscriptions(user_id,plan_id,updated_at) VALUES(?,?,?)',
        [id, plan, now],
      );
    }
    store.db.execute(
      "INSERT INTO member_state VALUES('suspended','suspended',1)",
    );
    store.db.execute("INSERT INTO member_state VALUES('gold','active',1)");
    store.db.execute(
      '''INSERT INTO billing_events(id,user_id,request_key,previous_plan_id,plan_id,amount_krw,created_at)
      VALUES('old','basic','old','basic','gold',19900,?)''',
      [now],
    );

    final cookie = await login();
    final response = await req('GET', 'billing/overview', cookie: cookie);
    expect(response.statusCode, 200);
    final billing = await payload(response);
    expect(billing, {
      'billingMode': 'simulated',
      'currency': 'KRW',
      'planCounts': {'basic': 2, 'blue': 2, 'gold': 1},
      'simulatedMonthlyEquivalentKrw': 39700,
      'actualCollectedKrw': 0,
    });
    final operationalOverview = await payload(
      await req('GET', 'overview?source=live&days=30', cookie: cookie),
    );
    expect(operationalOverview['billing'], billing);
  });

  test('구독 테이블 이전 데이터베이스에서도 정상 보호자를 기본 등급으로 집계한다', () async {
    const now = '2026-11-29T00:00:00Z';
    store.db.execute("INSERT INTO users VALUES('parent','parent',?)", [now]);
    store.db.execute("INSERT INTO users VALUES('child','child',?)", [now]);
    store.db.execute('DROP TABLE subscriptions');
    final response = await req(
      'GET',
      'billing/overview',
      cookie: await login(),
    );
    expect(response.statusCode, 200);
    final billing = await payload(response);
    expect(billing['planCounts'], {'basic': 1, 'blue': 0, 'gold': 0});
    expect(billing['simulatedMonthlyEquivalentKrw'], 0);
    expect(billing['actualCollectedKrw'], 0);
  });

  test('운영자 암호 변경 시 변경 전 세션을 만료시킨다', () async {
    final oldCookie = await login();
    api = AdminApi(
      store,
      mode: ConsoleMode.live,
      username: 'operator',
      password: 'new-test-only-value',
    );
    expect((await req('GET', 'users', cookie: oldCookie)).statusCode, 401);
    final response = await req(
      'POST',
      'login',
      body: {'username': 'operator', 'password': 'new-test-only-value'},
    );
    expect(response.statusCode, 200);
    expect(
      (await req(
        'GET',
        'users',
        cookie: response.headers['set-cookie']!.split(';').first,
      )).statusCode,
      200,
    );
  });
  test('외부 운영 로그인에는 올바른 TOTP와 보안 쿠키가 필요하다', () async {
    const secret = 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ';
    AdminApi liveApi() => AdminApi(
      store,
      mode: ConsoleMode.live,
      username: 'operator',
      password: 'test-only-value',
      totpKey: decodeTotp(secret),
      secureCookie: true,
      publicOrigin: 'https://admin.example.test',
    );
    api = liveApi();
    final credentials = {'username': 'operator', 'password': 'test-only-value'};
    expect((await req('POST', 'login', body: credentials)).statusCode, 401);
    final counter = ByteData(8)
      ..setUint64(0, DateTime.now().millisecondsSinceEpoch ~/ 30000);
    final digest = Hmac(
      sha1,
      utf8.encode('12345678901234567890'),
    ).convert(counter.buffer.asUint8List()).bytes;
    final offset = digest.last & 15;
    final n =
        ByteData.sublistView(Uint8List.fromList(digest)).getUint32(offset) &
        0x7fffffff;
    final input = {
      ...credentials,
      'otp': (n % 1000000).toString().padLeft(6, '0'),
    };
    final reply = await req('POST', 'login', body: input);
    expect(reply.statusCode, 200);
    expect(reply.headers['set-cookie'], contains('; Secure'));
    store.db.close();
    store = Store(dbPath, schema);
    api = liveApi();
    expect((await req('POST', 'login', body: input)).statusCode, 401);
    expect(store.count('SELECT count(*) FROM admin_sessions'), 1);
  });
  test('Android 세션 해지, 재전송, 복구, 낡은 요청과 개인정보 최소 조회', () async {
    configureDataMode(store, ConsoleMode.demo);
    final cookie = await login(), id = 'IC-10001';
    store.db.execute('INSERT INTO sessions VALUES(?,?,?,NULL)', [
      sha256.convert(utf8.encode('mobile')).toString(),
      id,
      '2099-01-01T00:00:00Z',
    ]);
    final searched = await payload(
      await req('GET', 'users?q=$id&role=parent', cookie: cookie),
    );
    expect(searched['total'], 1);
    expect((searched['items'] as List).single.keys.toSet(), {
      'id',
      'role',
      'createdAt',
      'status',
      'revision',
    });
    final suspend = {
      'status': 'suspended',
      'expectedRevision': 0,
      'reason': '지원 요청에 따라 정지',
    };
    final path = 'users/$id/status';
    expect(
      (await req(
        'PATCH',
        path,
        cookie: cookie,
        body: {...suspend, 'reason': ' '},
      )).statusCode,
      422,
    );
    for (var i = 0; i < 2; i++) {
      expect(
        (await req('PATCH', path, cookie: cookie, body: suspend)).statusCode,
        200,
      );
    }
    expect(
      (await req(
        'PATCH',
        path,
        cookie: cookie,
        body: {...suspend, 'reason': '다른 조치 사유'},
      )).statusCode,
      409,
    );
    expect(
      store.count(
        'SELECT count(*) FROM sessions WHERE user_id=? AND revoked_at IS NULL',
        [id],
      ),
      0,
    );
    expect(store.history('member', id), hasLength(1));
    expect(
      (await req(
        'PATCH',
        path,
        cookie: cookie,
        body: {'status': 'active', 'expectedRevision': 0, 'reason': '복구 요청'},
      )).statusCode,
      409,
    );
    expect(
      (await req(
        'PATCH',
        path,
        cookie: cookie,
        body: {'status': 'active', 'expectedRevision': 1, 'reason': '복구 확인'},
      )).statusCode,
      200,
    );
    expect(
      store.count(
        'SELECT count(*) FROM sessions WHERE user_id=? AND revoked_at IS NULL',
        [id],
      ),
      0,
    );
    store.db.close();
    store = Store(dbPath, schema);
    expect(store.member(id)['status'], 'active');
    expect(store.history('member', id), hasLength(2));
    store.setMember(
      id,
      'suspended',
      2,
      suspend['reason']! as String,
      'operator',
    );
    expect(
      () => store.setMember(
        id,
        'suspended',
        0,
        suspend['reason']! as String,
        'operator',
      ),
      throwsA(isA<ApiError>().having((e) => e.status, 'status', 409)),
    );
    expect(store.history('member', id), hasLength(3));
  });
  test('신고 결정과 게시 상태는 한 번만 저장되며 서로 다른 두 결정은 충돌한다', () async {
    configureDataMode(store, ConsoleMode.demo);
    final cookie = await login();
    final initial = await payload(
      await req(
        'GET',
        'moderation?status=pending&kind=comment',
        cookie: cookie,
      ),
    );
    final id = initial['items'][0]['id'];
    final details = await payload(
      await req('GET', 'moderation/$id', cookie: cookie),
    );
    expect(details.containsKey('reporter_id'), false);
    expect(details['body'], isNotEmpty);
    final before = store.count(
      "SELECT count(*) FROM moderation_reports WHERE status='pending'",
    );
    final decision = {'decision': 'hidden', 'reason': '신고된 표현을 확인했습니다.'};
    for (var i = 0; i < 2; i++) {
      expect(
        (await req(
          'POST',
          'moderation/$id/decision',
          cookie: cookie,
          body: decision,
        )).statusCode,
        200,
      );
    }
    expect(
      (await req(
        'POST',
        'moderation/$id/decision',
        cookie: cookie,
        body: {...decision, 'reason': '다른 조치 사유'},
      )).statusCode,
      409,
    );
    expect(
      (await req(
        'POST',
        'moderation/$id/decision',
        cookie: cookie,
        body: {...decision, 'decision': 'kept'},
      )).statusCode,
      409,
    );
    expect(store.caseDetail(id)['hidden'], 1);
    expect(store.history('moderation', id), hasLength(1));
    expect(
      store.count(
        "SELECT count(*) FROM moderation_reports WHERE status='pending'",
      ),
      before - 1,
    );
    final keep = store.cases('pending', 'post', 0)['items'][0]['id'];
    expect(
      (await req(
        'POST',
        'moderation/$keep/decision',
        cookie: cookie,
        body: {'decision': 'kept', 'reason': '이용 규칙에 맞는 글입니다.'},
      )).statusCode,
      200,
    );
    expect(store.caseDetail(keep)['hidden'], 0);
  });
  test('로컬 작업 공간은 빈 회원 목록에서 시작하고 운영 DB와 분리한다', () async {
    configureDataMode(store, ConsoleMode.local);
    api = AdminApi(store, mode: ConsoleMode.local);
    final response = await req('POST', 'demo-session', body: {});
    final session = await payload(response);
    expect(session['operator'], '로컬 운영자');
    expect(session['local'], true);
    expect(session['demo'], false);
    final cookie = response.headers['set-cookie']!.split(';').first;
    final overview = await payload(
      await req('GET', 'overview', cookie: cookie),
    );
    expect(overview['members'], 0);
    expect(overview['attempts'], 0);
    configureDataMode(store, ConsoleMode.local);
    expect(() => configureDataMode(store, ConsoleMode.demo), throwsStateError);
    expect(() => configureDataMode(store, ConsoleMode.live), throwsStateError);
  });
  test('시연 모드로 열 수 없는 기존 운영 DB에는 스키마도 쓰지 않는다', () {
    final path = '${tmp.path}/legacy.sqlite3';
    var legacy = sqlite3.open(path);
    legacy.execute('''
      CREATE TABLE users(id TEXT PRIMARY KEY, role TEXT NOT NULL, created_at TEXT NOT NULL);
      INSERT INTO users VALUES('legacy-member','parent','2026-11-29');
    ''');
    legacy.close();
    expect(
      () => openConsoleStore(path, schema, ConsoleMode.demo),
      throwsStateError,
    );
    legacy = sqlite3.open(path);
    addTearDown(() => legacy.close());
    expect(
      legacy
          .select("SELECT name FROM sqlite_schema WHERE type='table'")
          .map((r) => r['name']),
      ['users'],
    );
    expect(
      legacy.select('PRAGMA journal_mode').single['journal_mode'],
      'delete',
    );
  });
  test('실기기, 합성, 출처 미확인 집계 및 시연 DB 격리', () {
    configureDataMode(store, ConsoleMode.demo);
    final live = store.overview(7, 'live'),
        demo = store.overview(7, 'synthetic');
    expect(live['attempts'], 0);
    expect(live['lastUpload'], isNull);
    expect(demo['attempts'], greaterThan(0));
    expect(demo['series'], hasLength(7));
    expect(demo['families'], 62);
    expect(demo['members'], 148);
    store.db.execute(
      "INSERT INTO ops_events(at_ms,kind,source,outcome,code,request_id) VALUES(?,'upload','unknown','error','INVALID_REQUEST','rq')",
      [DateTime.now().millisecondsSinceEpoch],
    );
    expect(store.overview(7, 'unknown')['uploadErrors'], 1);
    expect(store.overview(7, 'live')['uploadErrors'], 0);
    final prev = store.count('SELECT count(*) FROM users');
    configureDataMode(store, ConsoleMode.demo);
    expect(store.count('SELECT count(*) FROM users'), prev);
    expect(() => configureDataMode(store, ConsoleMode.live), throwsStateError);
  });
  test('첫 검토 대상과 미처리 목록은 같은 접수 순서를 사용한다', () {
    configureDataMode(store, ConsoleMode.demo);
    List<String> ids(Json result, String key) =>
        (result[key] as List).map((r) => r['id'] as String).toList();
    final queue = ids(store.overview(7, 'synthetic'), 'reviewQueue');
    final pending = ids(store.cases('pending', '', 0), 'items');
    expect(queue, pending.take(4).toList());
    expect(
      store.caseDetail(queue.first)['createdAt'],
      store.overview(7, 'live')['oldestPending'],
    );
    for (final id in pending) {
      store.decide(id, 'kept', '검토 완료', '시연 운영자');
      final next = ids(store.overview(7, 'synthetic'), 'reviewQueue');
      expect(next, isNot(contains(id)));
      expect(
        next,
        ids(store.cases('pending', '', 0), 'items').take(4).toList(),
      );
    }
    expect(store.overview(7, 'synthetic')['oldestPending'], isNull);
  });
  test('운영 오류를 종류별로 찾고 선택한 기간과 출처를 지킨다', () async {
    final cookie = await login();
    final initial = store.overview(7, 'live');
    final start = initial['periodStart'] as int;
    final now = initial['asOf'] as int;
    expect((start + Store.kstMs) % Store.dayMs, 0);
    void event(
      int at,
      String kind,
      String source,
      String outcome,
      String code,
      String id,
    ) {
      store.db.execute(
        'INSERT INTO ops_events(at_ms,kind,source,outcome,code,request_id) VALUES(?,?,?,?,?,?)',
        [at, kind, source, outcome, code, id],
      );
    }

    event(start - 1, 'upload', 'live', 'ok', '', 'old-upload');
    event(now + Store.dayMs, 'upload', 'live', 'ok', '', 'future-upload');
    event(start, 'report', 'live', 'rules', '', 'report-success');
    event(start, 'report', 'live', 'error', 'MODEL_ERROR', 'early-report');
    event(start, 'report', 'synthetic', 'error', 'MODEL_ERROR', 'other-source');
    event(start, 'consent', 'shared', 'revoked', '', 'confirmed');
    event(start - 1, 'consent', 'shared', 'revoked', '', 'old-consent');
    for (var i = 0; i < 31; i++) {
      event(now, 'upload', 'live', 'error', 'INVALID_REQUEST', 'upload-$i');
    }

    final all = await payload(await req('GET', 'overview', cookie: cookie));
    expect(all['attempts'], 31);
    expect(all['uploadSuccesses'], 0);
    expect(all['lastUpload'], start - 1);
    expect(all['lastReport'], start);
    expect(all['consentRevocations'], 1);
    expect(all['matchingErrors'], 32);
    expect(all['recentErrors'], hasLength(30));
    expect((all['recentErrors'] as List).first['requestId'], 'upload-30');

    final filtered = await payload(
      await req(
        'GET',
        'overview?errorKind=report&errorCode=MODEL_ERROR',
        cookie: cookie,
      ),
    );
    expect(filtered['matchingErrors'], 1);
    expect(
      (filtered['recentErrors'] as List).single['requestId'],
      'early-report',
    );
    expect(filtered['errorGroups'], hasLength(2));
    expect(store.overview(7, 'unknown')['consentRevocations'], 1);
    expect(
      (await req(
        'GET',
        'overview?errorKind=consent',
        cookie: cookie,
      )).statusCode,
      422,
    );
  });
}
