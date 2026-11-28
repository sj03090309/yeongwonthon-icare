import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class DeviceBridge {
  DeviceBridge({bool? android, MethodChannel? channel})
    : _android =
          android ??
          (!kIsWeb && defaultTargetPlatform == TargetPlatform.android),
      _channel = channel ?? const MethodChannel('icare/device/v1');

  final bool _android;
  final MethodChannel _channel;

  Future<Map<String, dynamic>> _invoke(
    String method,
    Map<String, dynamic> unsupported, [
    Map<String, dynamic>? arguments,
  ]) async {
    if (!_android) return unsupported;
    try {
      return await _channel.invokeMapMethod<String, dynamic>(
            method,
            arguments,
          ) ??
          unsupported;
    } on MissingPluginException {
      return unsupported;
    }
  }

  Future<Map<String, dynamic>> getCapabilities() => _invoke('getCapabilities', {
    'platform': 'unsupported',
    'usageAccess': false,
    'usageQuerySupported': false,
    'enforcement': 'unsupported',
    'reason': 'UNSUPPORTED',
  });

  Future<Map<String, dynamic>> openUsageAccessSettings() => _invoke(
    'openUsageAccessSettings',
    {'opened': false, 'reason': 'UNSUPPORTED'},
  );
  Future<Map<String, dynamic>> openSystemUsageSettings() => _invoke(
    'openSystemUsageSettings',
    {'opened': false, 'reason': 'UNSUPPORTED'},
  );
  Future<Map<String, dynamic>> getCollectionStatus() => _invoke(
    'getCollectionStatus',
    {'enabled': false, 'pendingBatches': 0, 'lastError': 'UNSUPPORTED'},
  );

  Future<Map<String, dynamic>> getCollectionPeriods() => _invoke(
    'getCollectionPeriods',
    {'status': 'unsupported', 'periods': <dynamic>[]},
  );

  Future<Map<String, dynamic>> queryDailyUsage({
    required int fromUtcMs,
    required int toUtcMs,
    required String timeZone,
  }) => _invoke(
    'queryDailyUsage',
    {'status': 'unsupported', 'rows': <dynamic>[]},
    {'fromUtcMs': fromUtcMs, 'toUtcMs': toUtcMs, 'timeZone': timeZone},
  );
}
