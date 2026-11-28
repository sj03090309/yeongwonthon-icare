import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icare_home/features/parent_home/session_store.dart';
import 'package:icare_home/platform/activity_batch.dart';
import 'package:icare_home/platform/activity_collector.dart';
import 'package:icare_home/platform/collection_bridge.dart';
import 'package:icare_home/platform/collection_runner.dart';
import 'package:icare_home/platform/device_bridge.dart';

class MemorySession implements SessionStore {
  @override
  Future<String?> read() async =>
      jsonEncode({'token': 'secret', 'device': 'device', 'id': 'child'});
  @override
  Future<void> write(String data) async {}
  @override
  Future<void> clear() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/collection');
  const deviceChannel = MethodChannel('test/device');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockMethodCallHandler(deviceChannel, null);
  });

  test('pending withdrawal is retried without restarting collection', () async {
    final methods = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      return switch (call.method) {
        'status' => {'enabled': false, 'epoch': '', 'withdrawalPending': true},
        'sendWithdrawal' => 'RETRY',
        _ => throw StateError('unexpected call'),
      };
    });
    final runner = CollectionRunner(
      base: 'https://example.test',
      childId: 'child',
      session: MemorySession(),
      bridge: CollectionBridge(
        'https://example.test',
        'child',
        scope: CollectionBridge.scopeFor(
          'https://example.test',
          'child',
          'device',
        ),
        channel: channel,
      ),
      collector: ActivityCollector(
        DeviceBridge(android: true, channel: deviceChannel),
        UsageBatchBuilder(publicApps: {}),
      ),
      client: MockClient(
        (_) async => throw StateError('unexpected network request'),
      ),
    );
    expect(await runner.run(), false);
    expect(methods, ['status', 'sendWithdrawal']);
  });

  test(
    'withdrawn server consent clears local queue without collecting',
    () async {
      final methods = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        methods.add(call.method);
        return switch (call.method) {
          'status' => {
            'enabled': true,
            'epoch': 'epoch',
            'withdrawalPending': false,
          },
          'disable' => true,
          _ => throw StateError('unexpected call'),
        };
      });
      final runner = CollectionRunner(
        base: 'https://example.test',
        childId: 'child',
        session: MemorySession(),
        bridge: CollectionBridge(
          'https://example.test',
          'child',
          scope: CollectionBridge.scopeFor(
            'https://example.test',
            'child',
            'device',
          ),
          channel: channel,
        ),
        collector: ActivityCollector(
          DeviceBridge(android: true, channel: deviceChannel),
          UsageBatchBuilder(publicApps: {}),
        ),
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'id': 'child',
              'role': 'child',
              'family': {'id': 'family'},
              'scopes': [],
            }),
            200,
          ),
        ),
      );
      expect(await runner.run(), true);
      expect(methods, ['status', 'disable']);
    },
  );
  test('collects partial observations and sends queued batches', () async {
    final methods = <String>[];
    Map<dynamic, dynamic>? queued;
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      switch (call.method) {
        case 'status':
          return {
            'enabled': true,
            'epoch': 'epoch',
            'withdrawalPending': false,
          };
        case 'send':
          return 'SENT';
        case 'enqueue':
          queued = call.arguments;
          return 'queued';
        default:
          throw StateError('unexpected call');
      }
    });
    final from = DateTime.utc(2026, 1, 1).millisecondsSinceEpoch;
    final to = from + 3600000;
    messenger.setMockMethodCallHandler(deviceChannel, (call) async {
      switch (call.method) {
        case 'getCollectionPeriods':
          return {
            'status': 'ok',
            'timeZone': 'UTC',
            'periods': [
              {'fromUtcMs': from, 'toUtcMs': to},
            ],
          };
        case 'queryDailyUsage':
          return {
            'status': 'ok',
            'quality': 'partial',
            'period': {'fromUtcMs': from, 'toUtcMs': to, 'timeZone': 'UTC'},
            'rows': [
              {'localDate': '2026-01-01', 'appId': 'app', 'durationMs': 1000},
            ],
          };
        default:
          throw StateError('unexpected call');
      }
    });
    final runner = CollectionRunner(
      base: 'https://example.test',
      childId: 'child',
      session: MemorySession(),
      bridge: CollectionBridge(
        'https://example.test',
        'child',
        scope: CollectionBridge.scopeFor(
          'https://example.test',
          'child',
          'device',
        ),
        channel: channel,
      ),
      collector: ActivityCollector(
        DeviceBridge(android: true, channel: deviceChannel),
        UsageBatchBuilder(publicApps: {}),
      ),
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'id': 'child',
            'role': 'child',
            'family': {'id': 'family'},
            'scopes': ['usage'],
          }),
          200,
        ),
      ),
    );
    expect(await runner.run(), true);
    expect(methods, ['status', 'send', 'enqueue', 'send']);
    final batch = jsonDecode(queued!['payload'] as String);
    expect(batch['usage'][0]['quality'], 'partial');
    expect(queued!['epoch'], 'epoch');
  });
  test(
    'records a snapshot offline for a previously verified account',
    () async {
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        switch (call.method) {
          case 'status':
            return {
              'enabled': true,
              'epoch': 'epoch',
              'withdrawalPending': false,
            };
          case 'enqueue':
            return 'queued';
          default:
            throw StateError('unexpected call');
        }
      });
      final from = DateTime.utc(2026, 1, 1).millisecondsSinceEpoch;
      final to = from + 3600000;
      messenger.setMockMethodCallHandler(deviceChannel, (call) async {
        switch (call.method) {
          case 'getCollectionPeriods':
            return {
              'status': 'ok',
              'timeZone': 'UTC',
              'periods': [
                {'fromUtcMs': from, 'toUtcMs': to},
              ],
            };
          case 'queryDailyUsage':
            return {
              'status': 'ok',
              'quality': 'partial',
              'period': {'fromUtcMs': from, 'toUtcMs': to, 'timeZone': 'UTC'},
              'rows': [
                {'localDate': '2026-01-01', 'appId': 'app', 'durationMs': 1000},
              ],
            };
          default:
            throw StateError('unexpected call');
        }
      });
      final runner = CollectionRunner(
        base: 'https://example.test',
        childId: 'child',
        session: MemorySession(),
        bridge: CollectionBridge(
          'https://example.test',
          'child',
          scope: CollectionBridge.scopeFor(
            'https://example.test',
            'child',
            'device',
          ),
          channel: channel,
        ),
        collector: ActivityCollector(
          DeviceBridge(android: true, channel: deviceChannel),
          UsageBatchBuilder(publicApps: {}),
        ),
        client: MockClient((_) async => throw http.ClientException('offline')),
      );
      expect(await runner.run(), false);
      expect(calls, ['status', 'enqueue']);
    },
  );
}
