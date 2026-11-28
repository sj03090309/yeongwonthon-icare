import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'demo.dart' show ConsoleMode;
import 'store.dart';

Response _json(
  Object value, {
  int status = 200,
  Map<String, String> extra = const {},
}) => Response(
  status,
  body: jsonEncode(value),
  headers: {
    'content-type': 'application/json; charset=utf-8',
    'cache-control': 'no-store',
    'x-content-type-options': 'nosniff',
    ...extra,
  },
);
bool _equal(String a, String b) {
  final x = sha256.convert(utf8.encode(a)).bytes,
      y = sha256.convert(utf8.encode(b)).bytes;
  var diff = 0;
  for (var i = 0; i < x.length; i++) {
    diff |= x[i] ^ y[i];
  }
  return diff == 0;
}

String _token() =>
    base64UrlEncode(List<int>.generate(32, (_) => Random.secure().nextInt(256)))
        .replaceAll('=', '');
String _hash(String s) => sha256.convert(utf8.encode(s)).toString();

List<int> decodeTotp(String secret) {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  final bytes = <int>[];
  var bits = 0, buffer = 0;
  for (final c
      in secret
          .toUpperCase()
          .replaceAll(' ', '')
          .replaceAll(RegExp(r'=+$'), '')
          .split('')) {
    final index = alphabet.indexOf(c);
    if (index < 0) throw const FormatException('TOTP 비밀 키 형식을 확인해 주세요.');
    buffer = (buffer << 5) | index;
    bits += 5;
    if (bits >= 8) {
      bits -= 8;
      bytes.add((buffer >> bits) & 255);
      buffer &= (1 << bits) - 1;
    }
  }
  if (bytes.length < 10) throw const FormatException('TOTP 비밀 키 길이를 확인해 주세요.');
  return bytes;
}

int? _otpCounter(String input, List<int> key, int atMs) {
  if (!RegExp(r'^\d{6}$').hasMatch(input)) return null;
  final now = atMs ~/ 30000;
  for (final counter in [now + 1, now, now - 1]) {
    final b = ByteData(8)..setUint64(0, counter);
    final digest = Hmac(sha1, key).convert(b.buffer.asUint8List()).bytes;
    final i = digest.last & 15;
    final n =
        ((digest[i] & 127) << 24) |
        (digest[i + 1] << 16) |
        (digest[i + 2] << 8) |
        digest[i + 3];
    if (_equal((n % 1000000).toString().padLeft(6, '0'), input)) return counter;
  }
  return null;
}

class AdminApi {
  final Store store;
  final ConsoleMode mode;
  final bool secureCookie;
  String? get localOperator => switch (mode) {
    ConsoleMode.demo => '시연 운영자',
    ConsoleMode.local => '로컬 운영자',
    ConsoleMode.live => null,
  };
  final String username, password;
  final String? publicOrigin;
  final List<int>? totpKey;
  late final _sessionKey = sha256
      .convert(
        utf8.encode(
          jsonEncode([
            mode.name,
            username,
            password,
            totpKey,
            secureCookie,
            publicOrigin,
          ]),
        ),
      )
      .bytes;
  late final _otpScope = _hash(jsonEncode([username, totpKey]));
  final router = Router();
  AdminApi(
    this.store, {
    required this.mode,
    this.username = '',
    this.password = '',
    this.secureCookie = false,
    this.publicOrigin,
    this.totpKey,
  }) {
    router.get('/v1/admin/session', (Request r) {
      final operator = actor(r);
      return _json({
        'authenticated': operator != null,
        'operator': operator,
        'demo': mode == ConsoleMode.demo,
        'local': mode == ConsoleMode.local,
        'totp': totpKey != null,
      });
    });
    router.post('/v1/admin/login', _login);
    router.post('/v1/admin/demo-session', (Request r) {
      final operator = localOperator;
      if (operator == null)
        throw const ApiError(404, '이 환경에서는 로컬 세션을 사용할 수 없습니다.');
      return store.transaction(() => _createSession(operator));
    });
    router.post('/v1/admin/logout', (Request r) {
      final cookie = _cookie(r);
      if (cookie != null)
        store.db.execute('DELETE FROM admin_sessions WHERE token_hash=?', [
          _sessionHash(cookie),
        ]);
      return _json({'ok': true}, extra: {'set-cookie': _setCookie('', 0)});
    });
    router.get('/v1/admin/overview', (Request r) {
      final values = r.url.queryParameters,
          days = int.tryParse(values['days'] ?? '7');
      if (![7, 14, 30].contains(days))
        throw const ApiError(422, '기간을 선택해 주세요.');
      final source = _option(
        values['source'] ?? (mode == ConsoleMode.demo ? 'synthetic' : 'live'),
        ['synthetic', 'live', 'unknown'],
      );
      final errorKind = _option(values['errorKind'] ?? '', [
        '',
        'upload',
        'report',
      ]);
      final errorCode = values['errorCode'] ?? '';
      if (errorCode.length > 64 ||
          !RegExp(r'^[A-Z0-9_]*$').hasMatch(errorCode)) {
        throw const ApiError(422, '오류 유형이 올바르지 않습니다.');
      }
      return _json(
        store.overview(
          days!,
          source,
          errorKind: errorKind,
          errorCode: errorCode,
        ),
      );
    });
    router.get(
      '/v1/admin/billing/overview',
      (Request r) => _json(store.billingOverview()),
    );
    router.get('/v1/admin/users', (Request r) {
      final q = r.url.queryParameters;
      return _json(
        store.members(
          (q['q'] ?? '').trim(),
          _option(q['role'] ?? '', ['', 'parent', 'child']),
          _option(q['status'] ?? '', ['', 'active', 'suspended']),
          _offset(q),
        ),
      );
    });
    router.get(
      '/v1/admin/users/<id>',
      (Request r, String id) => _json(store.member(id)),
    );
    router.patch('/v1/admin/users/<id>/status', (Request r, String id) async {
      final b = await _object(r);
      final rev = b['expectedRevision'];
      if (rev is! int || rev < 0)
        throw const ApiError(422, '회원 상태를 새로고침해 주세요.');
      return _json(
        store.setMember(
          id,
          _option(b['status'], ['active', 'suspended']),
          rev,
          _reason(b['reason']),
          requireActor(r),
        ),
      );
    });
    router.get('/v1/admin/moderation', (Request r) {
      final q = r.url.queryParameters;
      return _json(
        store.cases(
          _option(q['status'] ?? '', ['', 'pending', 'hidden', 'kept']),
          _option(q['kind'] ?? '', ['', 'post', 'comment']),
          _offset(q),
        ),
      );
    });
    router.get(
      '/v1/admin/moderation/<id>',
      (Request r, String id) => _json(store.caseDetail(id)),
    );
    router.post('/v1/admin/moderation/<id>/decision', (
      Request r,
      String id,
    ) async {
      final b = await _object(r);
      return _json(
        store.decide(
          id,
          _option(b['decision'], ['hidden', 'kept']),
          _reason(b['reason']),
          requireActor(r),
        ),
      );
    });
  }

  String? _cookie(Request r) {
    for (final f in (r.headers['cookie'] ?? '').split(';')) {
      final part = f.trim();
      if (part.startsWith('icare_admin='))
        return part.substring('icare_admin='.length);
    }
    return null;
  }

  String _sessionHash(String token) =>
      Hmac(sha256, _sessionKey).convert(utf8.encode(token)).toString();

  String? actor(Request r) {
    final t = _cookie(r);
    if (t == null || t.isEmpty || t.length > 120) return null;
    final hits = store.rows(
      'SELECT operator FROM admin_sessions WHERE token_hash=? AND expires_ms>?',
      [_sessionHash(t), DateTime.now().millisecondsSinceEpoch],
    );
    if (hits.isEmpty) return null;
    final name = hits.single['operator'] as String;
    return name == (localOperator ?? username) ? name : null;
  }

  String requireActor(Request r) =>
      actor(r) ?? (throw const ApiError(401, '로그인이 필요합니다.'));
  Future<Response> handle(Request r) async {
    try {
      final path = r.requestedUri.path;
      if (!['GET', 'HEAD'].contains(r.method)) {
        final origin = r.headers['origin'];
        if (r.headers['x-icare-request'] != 'console' ||
            (origin != null &&
                origin != (publicOrigin ?? r.requestedUri.origin))) {
          throw const ApiError(403, '요청 출처를 확인할 수 없습니다.');
        }
      }
      if (!const {
        '/v1/admin/session',
        '/v1/admin/login',
        '/v1/admin/demo-session',
        '/v1/admin/logout',
      }.contains(path))
        requireActor(r);
      return await router.call(r);
    } on ApiError catch (e) {
      return _json({'error': e.message}, status: e.status);
    } on FormatException {
      return _json({'error': '요청 형식을 확인해 주세요.'}, status: 400);
    } catch (e) {
      stderr.writeln('관리자 API 처리 오류: ${e.runtimeType}');
      return _json({'error': '요청을 처리하지 못했습니다. 잠시 후 다시 시도해 주세요.'}, status: 500);
    }
  }

  String _setCookie(String token, int seconds) =>
      'icare_admin=$token; Path=/v1/admin; HttpOnly; SameSite=Strict; Max-Age=$seconds${secureCookie ? '; Secure' : ''}';
  Response _createSession(String name) {
    final token = _token(), now = DateTime.now().millisecondsSinceEpoch;
    store.db.execute('DELETE FROM admin_sessions WHERE expires_ms<=?', [now]);
    store.db.execute('INSERT INTO admin_sessions VALUES(?,?,?)', [
      _sessionHash(token),
      name,
      now + 8 * 3600000,
    ]);
    return _json(
      {
        'authenticated': true,
        'operator': name,
        'demo': mode == ConsoleMode.demo,
        'local': mode == ConsoleMode.local,
      },
      extra: {'set-cookie': _setCookie(token, 8 * 3600)},
    );
  }

  Future<Response> _login(Request r) async {
    if (mode != ConsoleMode.live)
      throw const ApiError(404, '이 환경에서는 운영 계정 로그인을 사용할 수 없습니다.');
    final b = await _object(r);
    final connection =
        r.context['shelf.io.connection_info'] as HttpConnectionInfo?;
    final client = connection?.remoteAddress.address ?? 'local',
        now = DateTime.now().millisecondsSinceEpoch;
    return store.transaction(() {
      store.db.execute('DELETE FROM admin_login_attempts WHERE at_ms<?', [
        now - 600000,
      ]);
      if (store.count(
            'SELECT COUNT(*) FROM admin_login_attempts WHERE client=?',
            [client],
          ) >=
          8) {
        return _json({'error': '잠시 후 로그인을 다시 시도해 주세요.'}, status: 429);
      }
      final name = b['username'], suppliedPassword = b['password'];
      if (name is! String ||
          suppliedPassword is! String ||
          password.isEmpty ||
          !_equal(name, username) ||
          !_equal(suppliedPassword, password) ||
          !_consumeOtp(b['otp'], now)) {
        store.db.execute('INSERT INTO admin_login_attempts VALUES(?,?)', [
          client,
          now,
        ]);
        return _json({'error': '계정과 인증 정보를 확인해 주세요.'}, status: 401);
      }
      store.db.execute('DELETE FROM admin_login_attempts WHERE client=?', [
        client,
      ]);
      return _createSession(username);
    });
  }

  bool _consumeOtp(Object? input, int now) {
    final key = totpKey;
    if (key == null) return true;
    if (input is! String) return false;
    final counter = _otpCounter(input, key, now);
    if (counter == null) return false;
    store.db.execute(
      '''
      INSERT INTO admin_totp_counters(scope,counter) VALUES(?,?)
      ON CONFLICT(scope) DO UPDATE SET counter=excluded.counter
      WHERE excluded.counter > admin_totp_counters.counter
    ''',
      [_otpScope, counter],
    );
    return store.db.updatedRows == 1;
  }

  static int _offset(Map<String, String> q) {
    final n = int.tryParse(q['offset'] ?? '0');
    if (n == null || n < 0 || n > 10000000)
      throw const ApiError(422, '페이지 번호를 확인해 주세요.');
    return n;
  }

  static String _option(dynamic v, List<String> allowed) {
    if (v is! String || !allowed.contains(v))
      throw const ApiError(422, '선택한 값이 올바르지 않습니다.');
    return v;
  }

  static String _reason(dynamic value) {
    if (value is! String ||
        value.trim().isEmpty ||
        value.trim().runes.length > 500)
      throw const ApiError(422, '사유를 1~500자로 입력해 주세요.');
    return value.trim();
  }

  static Future<Json> _object(Request r) async {
    if ((r.headers['content-type'] ?? '').split(';').first.trim() !=
        'application/json')
      throw const ApiError(415, 'JSON 본문이 필요합니다.');
    final buf = BytesBuilder(copy: false);
    await for (final part in r.read()) {
      if (buf.length + part.length > 8192)
        throw const ApiError(413, '입력한 내용이 너무 깁니다.');
      buf.add(part);
    }
    final v = jsonDecode(utf8.decode(buf.takeBytes()));
    if (v is! Json) throw const ApiError(422, '객체 형식이 필요합니다.');
    return v;
  }
}
