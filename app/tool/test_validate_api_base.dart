import 'dart:convert';
import 'dart:io';

void main() {
  final validator = File('tool/validate_api_base.dart').absolute.path;
  final dart = Platform.resolvedExecutable;
  String define(String value) =>
      base64.encode(utf8.encode('ICARE_API_BASE_URL=$value'));
  void check(String name, String mode, String defines, bool success) {
    final result = Process.runSync(dart, [validator, mode, defines]);
    if ((result.exitCode == 0) != success) {
      stderr.writeln(
        '$name: expected ${success ? 'success' : 'failure'}, got ${result.exitCode}\n${result.stderr}',
      );
      exitCode = 1;
    }
  }

  check('debug without address', 'debug', '', true);
  check('release without address', 'release', '', false);
  check('profile without address', 'profile', '', false);
  check('http address', 'release', define('http://example.com'), false);
  check('missing host', 'release', define('https:///path'), false);
  check('malformed define', 'release', '!!!', false);
  check(
    'valid https address',
    'release',
    define('https://api.example.com'),
    true,
  );
  check(
    'other defines',
    'release',
    '${base64.encode(utf8.encode('OTHER=value'))},${define('https://api.example.com')}',
    true,
  );
  check(
    'duplicate address uses last',
    'release',
    '${define('https://api.example.com')},${define('')}',
    false,
  );
  if (exitCode == 0) stdout.writeln('API build configuration checks passed.');
}
