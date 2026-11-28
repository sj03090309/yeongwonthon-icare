import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

typedef Json = Map<String, dynamic>;
List<Json> records(dynamic value) => (value as List).cast<Json>();

class ApiFailure implements Exception {
  final int status;
  final String message;
  const ApiFailure(this.status, this.message);
  @override
  String toString() => message;
}

class ConsoleApi {
  ConsoleApi({http.Client? client, Uri? origin})
    : client = client ?? http.Client(),
      origin = origin ?? Uri.base;
  final http.Client client;
  final Uri origin;
  bool quickSession = false;
  Future<Json>? _openingPreview;
  int _generation = 0;

  Future<Json> openWorkspace() async {
    final session = await _send('session');
    quickSession = session['demo'] == true || session['local'] == true;
    return quickSession && session['authenticated'] != true
        ? _openPreview()
        : session;
  }

  Future<Json> _openPreview() =>
      _openingPreview ??= _send('demo-session', method: 'POST', body: {})
          .then((value) {
            _generation++;
            return value;
          })
          .whenComplete(() => _openingPreview = null);
  void Function()? onExpired;
  Future<Json> call(
    String path, {
    String method = 'GET',
    Map<String, String>? query,
    Json? body,
  }) async {
    final generation = _generation;
    try {
      final result = await _send(
        path,
        method: method,
        query: query,
        body: body,
      );
      if (path == 'login' || path == 'logout') _generation++;
      return result;
    } on ApiFailure catch (e) {
      if (e.status != 401 ||
          path == 'login' ||
          path == 'logout' ||
          path == 'session') {
        rethrow;
      }
      if (!quickSession) {
        if (generation == _generation) {
          _generation++;
          onExpired?.call();
        }
        rethrow;
      }
      // The server rejected the request before performing an action.
      if (generation == _generation) await _openPreview();
      return _send(path, method: method, query: query, body: body);
    }
  }

  Future<Json> _send(
    String path, {
    String method = 'GET',
    Map<String, String>? query,
    Json? body,
  }) async {
    final uri = origin
        .resolve('/v1/admin/$path')
        .replace(queryParameters: query);
    final request = http.Request(method, uri)
      ..headers['x-icare-request'] = 'console';
    if (body != null) {
      request.headers['content-type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    try {
      final reply = await (() async => http.Response.fromStream(
        await client.send(request),
      ))().timeout(const Duration(seconds: 15));
      Object? decoded;
      try {
        decoded = jsonDecode(utf8.decode(reply.bodyBytes));
      } on FormatException {
        // Keep the HTTP status even when a gateway provides a non-JSON error.
      }
      if (reply.statusCode < 200 || reply.statusCode >= 300) {
        throw ApiFailure(
          reply.statusCode,
          decoded is Json && decoded['error'] is String
              ? decoded['error']
              : '요청을 처리하지 못했습니다.',
        );
      }
      if (decoded is Json) return decoded;
      throw const ApiFailure(0, '서버 응답을 읽을 수 없습니다.');
    } on TimeoutException {
      throw const ApiFailure(0, '서버 응답이 지연되고 있습니다. 다시 시도해 주세요.');
    } on http.ClientException {
      throw const ApiFailure(0, '서버에 연결하지 못했습니다. 연결 상태를 확인해 주세요.');
    }
  }
}
