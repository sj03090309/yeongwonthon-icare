import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icare_home/platform/child_collection_control.dart';
import 'package:icare_home/platform/collection_bridge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/control');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));
  test('verified family consent enables and schedules collection', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return switch (call.method) {
        'status' => {'enabled': false, 'withdrawalPending': false},
        'enable' => 'epoch',
        'schedule' => true,
        _ => throw StateError('unexpected call'),
      };
    });
    final control = ChildCollectionControl(
      (child, scope) => CollectionBridge(
        'https://example.test',
        child,
        scope: scope,
        channel: channel,
      ),
    );
    await control.sync('child', 'scope', {
      'role': 'child',
      'id': 'child',
      'family': {'id': 'family'},
      'scopes': ['usage'],
    });
    expect(calls, ['status', 'enable', 'schedule']);
  });
  test(
    'pending withdrawal prevents reenable and is scheduled for retry',
    () async {
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return call.method == 'status'
            ? {'enabled': false, 'withdrawalPending': true}
            : true;
      });
      final control = ChildCollectionControl(
        (child, scope) => CollectionBridge(
          'https://example.test',
          child,
          scope: scope,
          channel: channel,
        ),
      );
      await control.sync('child', 'scope', {
        'role': 'child',
        'id': 'child',
        'family': {'id': 'family'},
        'scopes': ['usage'],
      });
      expect(calls, ['status', 'schedule']);
    },
  );
  test('withdrawal stops locally before sending and schedules retry', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return switch (call.method) {
        'withdraw' => 'withdrawal',
        'schedule' => true,
        'sendWithdrawal' => 'RETRY',
        _ => throw StateError('unexpected call'),
      };
    });
    final control = ChildCollectionControl(
      (child, scope) => CollectionBridge(
        'https://example.test',
        child,
        scope: scope,
        channel: channel,
      ),
    );
    await control.withdraw('child', 'scope', 'token');
    expect(calls, ['withdraw', 'schedule', 'sendWithdrawal']);
  });
  test(
    'stale consent response cannot reenable collection after withdrawal',
    () async {
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return switch (call.method) {
          'withdraw' => 'id',
          'schedule' => true,
          'sendWithdrawal' => 'ACKNOWLEDGED',
          _ => throw StateError('unexpected call'),
        };
      });
      final control = ChildCollectionControl(
        (child, scope) => CollectionBridge(
          'https://example.test',
          child,
          scope: scope,
          channel: channel,
        ),
      );
      final staleGeneration = control.generation;
      await control.withdraw('child', 'scope', 'token');
      await control.sync('child', 'scope', {
        'role': 'child',
        'id': 'child',
        'family': {'id': 'family'},
        'scopes': ['usage'],
      }, generation: staleGeneration);
      expect(calls, ['withdraw', 'schedule', 'sendWithdrawal']);
    },
  );
  test(
    'withdrawal fences stale profile from another screen instance',
    () async {
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return switch (call.method) {
          'withdraw' => 'id',
          'schedule' => true,
          'sendWithdrawal' => 'ACKNOWLEDGED',
          _ => throw StateError('unexpected call'),
        };
      });
      CollectionBridge bridge(String child, String scope) => CollectionBridge(
        'https://example.test',
        child,
        scope: scope,
        channel: channel,
      );
      final olderScreen = ChildCollectionControl(bridge);
      final newerScreen = ChildCollectionControl(bridge);
      final generation = olderScreen.generation;
      await newerScreen.withdraw('child', 'scope', 'token');
      await olderScreen.sync('child', 'scope', {
        'role': 'child',
        'id': 'child',
        'family': {'id': 'family'},
        'scopes': ['usage'],
      }, generation: generation);
      expect(calls, ['withdraw', 'schedule', 'sendWithdrawal']);
    },
  );
}
