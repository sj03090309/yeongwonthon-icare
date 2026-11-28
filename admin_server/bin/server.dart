import 'dart:async';
import 'dart:io';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:icare_admin_server/api.dart';
import 'package:icare_admin_server/demo.dart';
import 'package:icare_admin_server/store.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;
import 'package:shelf_proxy/shelf_proxy.dart';
import 'package:shelf_static/shelf_static.dart';

Future<void> main(List<String> args) async {
  final env = Platform.environment,
      root = Directory.fromUri(Platform.script.resolve('../../'));
  final mode = switch (args) {
    [] || ['--live'] => ConsoleMode.live,
    ['--demo'] => ConsoleMode.demo,
    ['--local'] => ConsoleMode.local,
    _ => throw ArgumentError('실행 모드를 하나만 선택해 주세요.'),
  };
  final loopbackOnly = mode != ConsoleMode.live;
  final host = env['ICARE_ADMIN_HOST'] ?? '127.0.0.1';
  final local = InternetAddress.tryParse(host)?.isLoopback ?? false;
  final configuredOrigin = env['ICARE_PUBLIC_ORIGIN'];
  final originUri = configuredOrigin == null
      ? null
      : Uri.tryParse(configuredOrigin);
  if (configuredOrigin != null &&
      (originUri == null ||
          originUri.scheme != 'https' ||
          originUri.host.isEmpty ||
          originUri.userInfo.isNotEmpty ||
          originUri.hasQuery ||
          originUri.hasFragment ||
          (originUri.path.isNotEmpty && originUri.path != '/'))) {
    throw StateError('ICARE_PUBLIC_ORIGIN에는 공개 HTTPS 출처를 입력해 주세요.');
  }
  final publicOrigin = originUri?.origin;
  final totp = env['ICARE_ADMIN_TOTP_SECRET'];
  if (loopbackOnly && (!local || publicOrigin != null))
    throw StateError('로컬·시연 서버는 루프백 주소에서 실행해 주세요.');
  if (!local && publicOrigin == null)
    throw StateError('외부 수신 시 HTTPS 공개 주소를 ICARE_PUBLIC_ORIGIN에 지정해 주세요.');
  if (publicOrigin != null && (totp == null || totp.isEmpty))
    throw StateError('외부 운영 시 ICARE_ADMIN_TOTP_SECRET이 필요합니다.');
  final username = env['ICARE_ADMIN_USER'] ?? '',
      password = env['ICARE_ADMIN_PASSWORD'] ?? '';
  if (!loopbackOnly && (username.trim().isEmpty || password.isEmpty))
    throw StateError('ICARE_ADMIN_USER와 ICARE_ADMIN_PASSWORD가 필요합니다.');
  final dbPath =
      env['ICARE_DB_PATH'] ??
      switch (mode) {
        ConsoleMode.demo => '${root.path}/build/admin-demo.sqlite3',
        ConsoleMode.local => '${root.path}/build/admin-local.sqlite3',
        ConsoleMode.live => '${root.path}/server/icare.sqlite3',
      };
  File(dbPath).parent.createSync(recursive: true);
  final store = Store(dbPath, '${root.path}/server/internal/api/schema.sql');
  try {
    configureDataMode(store, mode);
    final api = AdminApi(
      store,
      mode: mode,
      username: username,
      password: password,
      publicOrigin: publicOrigin,
      secureCookie: publicOrigin?.startsWith('https://') ?? !local,
      totpKey: totp == null ? null : decodeTotp(totp),
    );
    final android = proxyHandler(
      env['ICARE_ANDROID_URL'] ?? 'http://127.0.0.1:18081',
    );
    final files = createStaticHandler(
      env['ICARE_ADMIN_WEB_DIR'] ?? '${root.path}/build/admin-web',
      defaultDocument: 'index.html',
    );
    Future<Response> handle(Request request) async {
      if (loopbackOnly &&
          ![
            'localhost',
            '127.0.0.1',
            '::1',
          ].contains(request.requestedUri.host))
        return Response.forbidden('로컬·시연 서버는 로컬에서만 이용할 수 있습니다.');
      final path = request.url.path;
      if (path == 'v1/admin' || path.startsWith('v1/admin/'))
        return api.handle(request);
      if (path.startsWith('v1/') || path == 'health') {
        // Only the mobile API's end-to-end headers belong on the internal connection.
        final mobile = request.change(
          headers: {
            for (final header in request.headers.keys)
              if (!const {
                'accept',
                'authorization',
                'content-type',
              }.contains(header))
                header: null,
          },
        );
        try {
          return await android(mobile);
        } on http.ClientException {
          return Response(
            502,
            body: jsonEncode({
              'error': {
                'code': 'UPSTREAM_UNAVAILABLE',
                'message': 'Android API에 연결할 수 없습니다.',
              },
            }),
            headers: {
              'content-type': 'application/json; charset=utf-8',
              'cache-control': 'no-store',
            },
          );
        }
      }
      return files(request);
    }

    final server = await io.serve(
      handle,
      host,
      int.parse(env['ICARE_ADMIN_PORT'] ?? '8811'),
    );
    print('아이케어 관리자 웹  http://$host:${server.port}/');
    final stop = Completer<void>();
    final signals = [
      ProcessSignal.sigint.watch().listen((_) {
        if (!stop.isCompleted) stop.complete();
      }),
      if (!Platform.isWindows)
        ProcessSignal.sigterm.watch().listen((_) {
          if (!stop.isCompleted) stop.complete();
        }),
    ];
    await stop.future;
    for (final signal in signals) {
      await signal.cancel();
    }
    await server.close(force: true);
  } finally {
    store.db.close();
  }
}
