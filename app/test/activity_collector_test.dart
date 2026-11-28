import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icare_home/platform/activity_batch.dart';
import 'package:icare_home/platform/activity_collector.dart';
import 'package:icare_home/platform/device_bridge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/collector');

  test(
    'queues dated snapshots with partial quality and original consent epoch',
    () async {
      final queued = <Map<String, dynamic>>[];
      final epochs = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'getCollectionPeriods') {
              return {
                'status': 'ok',
                'timeZone': 'UTC',
                'periods': [
                  {'fromUtcMs': 1767225600000, 'toUtcMs': 1767312000000},
                  {'fromUtcMs': 1767312000000, 'toUtcMs': 1767315600000},
                ],
              };
            }
            final args = call.arguments as Map;
            return {
              'status': 'ok',
              'quality': 'partial',
              'period': {
                'fromUtcMs': args['fromUtcMs'],
                'toUtcMs': args['toUtcMs'],
                'timeZone': args['timeZone'],
              },
              'rows': [
                {
                  'localDate': args['fromUtcMs'] == 1767225600000
                      ? '2026-01-01'
                      : '2026-01-02',
                  'appId': 'private.app',
                  'durationMs': 1000,
                },
              ],
              'missingIntervals': [],
            };
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      final collector = ActivityCollector(
        DeviceBridge(android: true, channel: channel),
        UsageBatchBuilder(publicApps: {}),
      );
      final count = await collector.collect(
        deviceId: 'device',
        consentVersion: 'v1',
        epoch: 'old',
        enqueue: (epoch, batch) async {
          epochs.add(epoch);
          queued.add(batch);
          return EnqueueResult.queued;
        },
      );
      expect(count, 2);
      expect(epochs, ['old', 'old']);
      expect((queued.first['usage'] as List).single['quality'], 'partial');
      expect(
        (queued.first['usage'] as List).single.containsKey('appKey'),
        false,
      );
    },
  );

  test('stops when consent epoch is rejected', () async {
    var queries = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getCollectionPeriods') {
            return {
              'status': 'ok',
              'timeZone': 'UTC',
              'periods': [
                {'fromUtcMs': 1767225600000, 'toUtcMs': 1767312000000},
                {'fromUtcMs': 1767312000000, 'toUtcMs': 1767315600000},
              ],
            };
          }
          queries++;
          final args = call.arguments as Map;
          return {
            'status': 'ok',
            'quality': 'partial',
            'period': {
              'fromUtcMs': args['fromUtcMs'],
              'toUtcMs': args['toUtcMs'],
              'timeZone': 'UTC',
            },
            'rows': [
              {'localDate': '2026-01-01', 'appId': 'app', 'durationMs': 1000},
            ],
            'missingIntervals': [],
          };
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    final collector = ActivityCollector(
      DeviceBridge(android: true, channel: channel),
      UsageBatchBuilder(publicApps: {}),
    );
    await expectLater(
      collector.collect(
        deviceId: 'device',
        consentVersion: 'v1',
        epoch: 'old',
        enqueue: (_, _) async => EnqueueResult.disabled,
      ),
      throwsA(isA<StateError>()),
    );
    expect(queries, 1);
  });
}
