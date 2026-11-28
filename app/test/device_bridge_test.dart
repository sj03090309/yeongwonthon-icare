import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icare_home/platform/device_bridge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('collection status reads the selected child queue', () async {
    const collection = MethodChannel('icare/collection');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(collection, (call) async {
          expect(call.method, 'status');
          expect(call.arguments, {
            'base': 'https://example.test',
            'childId': 'child', 'scope': 'scope',
          });
          return {
            'enabled': true,
            'pendingBatches': 2,
            'withdrawalPending': false,
          };
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(collection, null),
    );
    final status = await DeviceBridge(android: true)
        .getCollectionStatus(base: 'https://example.test', childId: 'child', scope: 'scope');
    expect(status['enabled'], true);
    expect(status['pendingBatches'], 2);
  });

  test('collection periods retain native timezone and boundaries', () async {
    const channel = MethodChannel('icare/device/v1');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'getCollectionPeriods');
          return {
            'timeZone': 'Asia/Seoul',
            'periods': [
              {'fromUtcMs': 1, 'toUtcMs': 2},
            ],
          };
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    final result = await DeviceBridge(android: true).getCollectionPeriods();
    expect(result['timeZone'], 'Asia/Seoul');
    expect(result['periods'], [
      {'fromUtcMs': 1, 'toUtcMs': 2},
    ]);
    expect(
      (await DeviceBridge(android: false).getCollectionPeriods())['status'],
      'unsupported',
    );
  });

  test(
    'non-Android devices report unsupported without invoking a channel',
    () async {
      final bridge = DeviceBridge(android: false);
      expect((await bridge.getCapabilities())['usageQuerySupported'], false);
      expect(
        (await bridge.queryDailyUsage(
          fromUtcMs: 0,
          toUtcMs: 1,
          timeZone: 'UTC',
        ))['status'],
        'unsupported',
      );
      expect((await bridge.openUsageAccessSettings())['opened'], false);
    },
  );

  test(
    'Android requests preserve the usage query contract and permission error',
    () async {
      const channel = MethodChannel('icare/device/v1');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            expect(call.method, 'queryDailyUsage');
            expect(call.arguments, {
              'fromUtcMs': 10,
              'toUtcMs': 20,
              'timeZone': 'UTC',
            });
            throw PlatformException(code: 'PERMISSION_REQUIRED');
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      final bridge = DeviceBridge(android: true);
      await expectLater(
        bridge.queryDailyUsage(fromUtcMs: 10, toUtcMs: 20, timeZone: 'UTC'),
        throwsA(
          isA<PlatformException>().having(
            (e) => e.code,
            'code',
            'PERMISSION_REQUIRED',
          ),
        ),
      );
    },
  );
}
