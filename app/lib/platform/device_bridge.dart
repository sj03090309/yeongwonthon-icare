import 'dart:convert';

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

  bool get isAndroid => _android;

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
  Future<Map<String, dynamic>> getCollectionStatus({
    String? base,
    String? childId,
    String? scope,
  }) async {
    final unavailable = {
      'enabled': false,
      'pendingBatches': 0,
      'lastError': 'UNSUPPORTED',
    };
    if (!_android) return unavailable;
    if (base == null || childId == null || scope == null || base.isEmpty || childId.isEmpty || scope.isEmpty) {
      return {
        'enabled': false,
        'pendingBatches': 0,
        'lastError': 'ACCOUNT_REQUIRED',
      };
    }
    try {
      return await const MethodChannel('icare/collection')
              .invokeMapMethod<String, dynamic>('status', {
                'base': base,
                'childId': childId,
                'scope': scope,
              }) ??
          unavailable;
    } on MissingPluginException {
      return unavailable;
    }
  }

  Future<Map<String, dynamic>> getCollectionPeriods({int? maxUtcMs}) => _invoke(
    'getCollectionPeriods',
    {'status': 'unsupported', 'periods': <dynamic>[]},
    maxUtcMs == null ? null : {'maxUtcMs': maxUtcMs},
  );

  Future<String?> prepareActivityUpload(String scope) async {
    final result = await _invoke('prepareActivityUpload', {}, {'scope': scope});
    return result['epoch'] as String?;
  }

  Future<void> cancelActivityUpload(String scope) async {
    await _invoke('cancelActivityUpload', {}, {'scope': scope});
  }

  Future<String> withdrawActivityConsent({
    required String scope,
    required String origin,
    required String token,
    required String childId,
    required bool begin,
  }) async {
    final result = await _invoke(
      'withdrawActivityConsent',
      const {'status': 'UNSUPPORTED'},
      {
        'scope': scope,
        'origin': origin,
        'token': token,
        'childId': childId,
        'begin': begin,
      },
    );
    return result['status'] as String;
  }

  Future<int> uploadActivity({
    required String scope,
    required String epoch,
    required String origin,
    required String token,
    Map<String, dynamic>? batch,
  }) async {
    final result = await _invoke('uploadActivity', {}, {
      'scope': scope,
      'epoch': epoch,
      'origin': origin,
      'token': token,
      if (batch != null) 'payload': jsonEncode(batch),
    });
    return result['uploadedCount'] as int? ?? 0;
  }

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
