import 'package:flutter/services.dart';

class AppPolicyBridge {
  static const _channel = MethodChannel('icare/app_policy');

  Future<Map<Object?, Object?>> capability() async =>
      await _channel.invokeMapMethod<Object?, Object?>('capability') ?? {};

  Future<Map<Object?, Object?>> apply(
    List<dynamic> policies, {
    String? scope,
    String? epoch,
  }) async =>
      await _channel.invokeMapMethod<Object?, Object?>('apply', {
        'policies': policies,
        'scope': ?scope,
        'epoch': ?epoch,
      }) ??
      {};

  Future<void> clear() async {
    final result = await apply(const []);
    final failures = result['releaseFailures'];
    if (failures is! List || failures.isNotEmpty) {
      throw StateError('앱 차단을 해제하지 못했어요.');
    }
  }
}
