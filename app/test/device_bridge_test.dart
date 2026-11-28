import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icare_home/platform/device_bridge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
