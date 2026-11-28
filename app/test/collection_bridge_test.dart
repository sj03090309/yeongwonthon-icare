import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icare_home/platform/activity_collector.dart';
import 'package:icare_home/platform/collection_bridge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('icare/collection-test');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'preserves batch bytes and distinguishes duplicate from withdrawal',
    () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return calls.length == 1 ? 'duplicate' : 'disabled';
      });
      final bridge = CollectionBridge(
        'https://example.test',
        'child',
        scope: 'scope',
        channel: channel,
      );
      final batch = {'batchId': 'id', 'usage': <Object>[]};
      expect(await bridge.enqueue('epoch', batch), EnqueueResult.duplicate);
      expect(await bridge.enqueue('epoch', batch), EnqueueResult.disabled);
      expect(calls.first.arguments['payload'], jsonEncode(batch));
      expect(calls.first.arguments['batchId'], 'id');
      expect(calls.first.arguments['childId'], 'child');
    },
  );

  test('does not persist token in queue operations', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'enable' ? 'epoch' : 'SENT';
    });
    final bridge = CollectionBridge(
      'https://example.test',
      'child',
      scope: 'scope',
      channel: channel,
    );
    expect(await bridge.enable(), 'epoch');
    expect(await bridge.send('secret'), 'SENT');
    expect(calls.first.arguments.containsKey('token'), false);
    expect(calls.last.arguments['token'], 'secret');
  });
}
