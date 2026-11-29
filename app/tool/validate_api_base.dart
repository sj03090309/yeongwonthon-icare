import 'dart:convert';
import 'dart:io';

void main(List<String> args) {
  final mode = args.isNotEmpty ? args[0].toLowerCase() : '';
  if (mode == 'debug') return;
  if (mode != 'release' && mode != 'profile') {
    stderr.writeln('Unknown Flutter build mode: $mode');
    exit(1);
  }

  String? address;
  try {
    for (final encoded in (args.length > 1 ? args[1] : '').split(',')) {
      if (encoded.isEmpty) continue;
      final entry = utf8.decode(base64.decode(base64.normalize(encoded)));
      if (entry.startsWith('ICARE_API_BASE_URL=')) {
        address = entry.substring('ICARE_API_BASE_URL='.length);
      }
    }
    final uri = Uri.tryParse(address ?? '');
    if (address == null ||
        address != address.trim() ||
        uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const FormatException('Invalid API address');
    }
  } on FormatException {
    stderr.writeln(
      'Release/profile builds require a valid HTTPS ICARE_API_BASE_URL. '
      'Pass --dart-define=ICARE_API_BASE_URL=https://your-api-host',
    );
    exit(1);
  }
}
