import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:icare_home/platform/activity_batch.dart';

void main() {
  test('단말이 제공한 새 앱 이름과 분류를 패키지명 없이 보낸다', () {
    final batch = UsageBatchBuilder().build(
      deviceId: 'device',
      consentVersion: 'v1',
      source: 'live',
      fromUtc: DateTime.utc(2026, 1, 1),
      toUtc: DateTime.utc(2026, 1, 2),
      timeZone: 'UTC',
      quality: 'partial',
      rows: [
        {
          'localDate': '2026-01-01',
          'appId': 'example.new.app',
          'appName': '새로운 앱',
          'category': 'social',
          'durationMs': 1000,
        },
      ],
    );
    final row = (batch['usage'] as List).single as Map<String, dynamic>;
    expect(row['appName'], '새로운 앱');
    expect(row['category'], 'social');
    expect(row['appKey'], isNot('example.new.app'));
    expect(jsonEncode(batch), isNot(contains('example.new.app')));
  });
  test(
    'matches partial snapshots to the same cutoff and classifies public apps',
    () {
      final batch = UsageBatchBuilder().build(
        deviceId: 'device',
        consentVersion: 'v1',
        source: 'live',
        fromUtc: DateTime.utc(2026, 1, 1),
        toUtc: DateTime.utc(2026, 1, 2),
        timeZone: 'UTC',
        quality: 'partial',
        comparisonUntil: '12:00',
        comparisonToUtc: DateTime.utc(2026, 1, 1, 12),
        rows: [
          {
            'localDate': '2026-01-01',
            'appId': 'com.roblox.client',
            'appName': 'Roblox',
            'category': 'game',
            'durationMs': 3600000,
            'nightDurationMs': 0,
            'timeBands': {'morning': 3600000},
          },
        ],
        comparisonRows: [
          {
            'localDate': '2026-01-01',
            'appId': 'com.roblox.client',
            'appName': 'Roblox',
            'category': 'game',
            'durationMs': 1800000,
            'nightDurationMs': 0,
            'timeBands': {'morning': 1800000},
          },
        ],
      );
      final row = (batch['usage'] as List).single;
      expect(row['appName'], 'Roblox');
      expect(row['category'], 'game');
      expect(row['quality'], 'partial');
      expect(row['comparison']['until'], '12:00');
      expect(row['comparison']['durationMs'], 1800000);
    },
  );

  test('preserves partial observation quality in every aggregated row', () {
    final batch = UsageBatchBuilder().build(
      deviceId: 'device',
      consentVersion: 'v1',
      source: 'live',
      fromUtc: DateTime.utc(2026, 1, 1),
      toUtc: DateTime.utc(2026, 1, 2),
      timeZone: 'UTC',
      quality: 'partial',
      rows: [
        {'localDate': '2026-01-01', 'appId': 'one', 'durationMs': 1000},
        {'localDate': '2026-01-01', 'appId': 'two', 'durationMs': 2000},
      ],
    );
    expect((batch['usage'] as List).single['quality'], 'partial');
  });

  test('unknown applications are aggregated without identifiers and retries are stable', () {
    final builder = UsageBatchBuilder();
    final rows = [
      {
        'localDate': '2026-11-28',
        'appId': 'com.roblox.client',
        'appName': 'Roblox',
        'category': 'game',
        'durationMs': 60000,
        'sessionCount': 1,
      },
      {
        'localDate': '2026-11-28',
        'appId': 'private.sensitive.one',
        'durationMs': 120000,
        'sessionCount': 1,
      },
      {
        'localDate': '2026-11-28',
        'appId': 'private.sensitive.two',
        'durationMs': 180000,
        'sessionCount': 2,
      },
    ];
    Map<String, dynamic> build(List<Map<String, Object>> values) =>
        builder.build(
          deviceId: 'device',
          consentVersion: 'v1',
          source: 'live',
          fromUtc: DateTime.utc(2026, 11, 28),
          toUtc: DateTime.utc(2026, 11, 29),
          timeZone: 'UTC',
          quality: 'estimated',
          rows: values,
        );
    final batch = build(rows);
    final reversed = build(rows.reversed.toList());
    expect(batch, reversed);
    final encoded = jsonEncode(batch);
    expect(encoded, isNot(contains('private.sensitive')));
    final usage = (batch['usage'] as List).cast<Map<String, dynamic>>();
    expect(usage, hasLength(2));
    expect(
      usage.singleWhere((row) => row['category'] == 'other')['durationMs'],
      300000,
    );
    expect(
      usage
          .singleWhere((row) => row['category'] == 'other')
          .containsKey('appKey'),
      false,
    );
    expect(
      usage.singleWhere((row) => row['category'] == 'game')['appName'],
      'Roblox',
    );
  });

  test('invalid duration and excessive intervals are rejected', () {
    final builder = UsageBatchBuilder();
    expect(
      () => builder.build(
        deviceId: 'd',
        consentVersion: 'v1',
        source: 'live',
        fromUtc: DateTime.utc(2026, 1, 1),
        toUtc: DateTime.utc(2026, 1, 2),
        timeZone: 'UTC',
        quality: 'estimated',
        rows: [
          {'localDate': '2026-01-01', 'appId': 'x', 'durationMs': -1},
        ],
      ),
      throwsFormatException,
    );
    expect(
      () => builder.build(
        deviceId: 'd',
        consentVersion: 'v1',
        source: 'live',
        fromUtc: DateTime.utc(2026, 1, 1),
        toUtc: DateTime.utc(2026, 1, 9),
        timeZone: 'UTC',
        quality: 'estimated',
        rows: [],
      ),
      throwsArgumentError,
    );
  });

  test('rejects unknown observation quality', () {
    expect(
      () => UsageBatchBuilder().build(
        deviceId: 'd',
        consentVersion: 'v1',
        source: 'live',
        fromUtc: DateTime.utc(2026, 1, 1),
        toUtc: DateTime.utc(2026, 1, 2),
        timeZone: 'UTC',
        quality: 'unknown',
        rows: [],
      ),
      throwsArgumentError,
    );
  });

  test('rejects duplicate app snapshots instead of double counting them', () {
    final builder = UsageBatchBuilder();
    final row = {'localDate': '2026-01-01', 'appId': 'one', 'durationMs': 1000};
    expect(
      () => builder.build(
        deviceId: 'd',
        consentVersion: 'v1',
        source: 'live',
        fromUtc: DateTime.utc(2026, 1, 1),
        toUtc: DateTime.utc(2026, 1, 2),
        timeZone: 'UTC',
        quality: 'estimated',
        rows: [row, row],
      ),
      throwsFormatException,
    );
  });
}
