import 'collection_bridge.dart';

/// Connects child account and consent events to the Android collection queue.
class ChildCollectionControl {
  ChildCollectionControl(this._bridge, {this.clearAppPolicies});
  final CollectionBridge Function(String childId, String scope) _bridge;
  final Future<void> Function()? clearAppPolicies;
  static int _generation = 0;
  static Future<void> _pending = Future.value();
  int get generation => _generation;

  Future<T> _serial<T>(Future<T> Function() operation) {
    final result = _pending.then((_) => operation());
    _pending = result.then<void>(
      (_) {},
      onError: (Object error, StackTrace trace) {},
    );
    return result;
  }

  Future<void> sync(
    String childId,
    String scope,
    Map<String, dynamic> profile, {
    int? generation,
  }) => _serial(() async {
    if (generation != null && generation != _generation) return;
    if (profile['role'] != 'child' || profile['id'] != childId) {
      throw StateError('child account mismatch');
    }
    final bridge = _bridge(childId, scope);
    final status = await bridge.status();
    if (status['withdrawalPending'] == true) {
      await bridge.schedule();
      return;
    }
    if (profile['family'] is Map &&
        profile['scopes'] is List &&
        (profile['scopes'] as List).contains('usage')) {
      await bridge.enable();
      await bridge.schedule();
    } else if (status['enabled'] == true &&
        status['epoch'] is String &&
        (status['epoch'] as String).isNotEmpty) {
      await bridge.disable(status['epoch'] as String);
      await clearAppPolicies?.call();
    }
  });

  Future<String> withdraw(String childId, String scope, String token) {
    _generation++;
    return _serial(() async {
      final bridge = _bridge(childId, scope);
      await bridge.withdraw();
      Object? clearError;
      try {
        await clearAppPolicies?.call();
      } catch (error) {
        clearError = error;
      }
      await bridge.schedule();
      final result = await bridge.sendWithdrawal(token);
      if (clearError != null) throw StateError('앱 차단 해제 상태를 확인하지 못했어요.');
      return result;
    });
  }

  Future<void> beforeConsentEnable(
    String childId,
    String scope,
    String token,
  ) async {
    final bridge = _bridge(childId, scope);
    if ((await bridge.status())['withdrawalPending'] != true) return;
    final result = await bridge.sendWithdrawal(token);
    if (result != 'ACKNOWLEDGED' && result != 'NO_PENDING') {
      await bridge.schedule();
      throw StateError('동의 철회를 서버에 반영한 뒤 다시 시도해 주세요.');
    }
  }
}
