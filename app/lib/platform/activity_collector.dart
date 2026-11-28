import 'activity_batch.dart';
import 'device_bridge.dart';

enum EnqueueResult { queued, duplicate, disabled }

typedef EnqueueBatch = Future<EnqueueResult> Function(
  String consentEpoch,
  Map<String, dynamic> batch,
);

/// Collects local-day snapshots; the queue must atomically validate the epoch.
class ActivityCollector {
  ActivityCollector(this._bridge, this._builder);
  final DeviceBridge _bridge;
  final UsageBatchBuilder _builder;

  Future<int> collect({
    required String deviceId,
    required String consentVersion,
    required String epoch,
    required EnqueueBatch enqueue,
  }) async {
    if (epoch.isEmpty) throw ArgumentError('missing consent epoch');
    final window = await _bridge.getCollectionPeriods();
    if (window['status'] != 'ok' ||
        window['timeZone'] is! String ||
        window['periods'] is! List) {
      throw const FormatException('invalid collection periods');
    }
    final zone = window['timeZone'] as String;
    final periods = window['periods'] as List;
    if (zone.isEmpty || periods.length > 7) {
      throw const FormatException('invalid collection periods');
    }
    int? previousEnd;
    var queued = 0;
    for (final item in periods) {
      if (item is! Map ||
          item['fromUtcMs'] is! int ||
          item['toUtcMs'] is! int) {
        throw const FormatException('invalid collection period');
      }
      final from = item['fromUtcMs'] as int, to = item['toUtcMs'] as int;
      if (from < 0 ||
          from >= to ||
          (previousEnd != null && previousEnd != from)) {
        throw const FormatException('invalid collection period');
      }
      previousEnd = to;
      final result = await _bridge.queryDailyUsage(
        fromUtcMs: from,
        toUtcMs: to,
        timeZone: zone,
      );
      final period = result['period'];
      final rows = result['rows'];
      final quality = result['quality'];
      if (result['status'] != 'ok' ||
          period is! Map ||
          period['fromUtcMs'] != from ||
          period['toUtcMs'] != to ||
          period['timeZone'] != zone ||
          rows is! List ||
          !const {'partial', 'estimated'}.contains(quality)) {
        throw const FormatException('invalid usage snapshot');
      }
      if (rows.isEmpty) continue;
      final batch = _builder.build(
        deviceId: deviceId,
        consentVersion: consentVersion,
        source: 'live',
        fromUtc: DateTime.fromMillisecondsSinceEpoch(from, isUtc: true),
        toUtc: DateTime.fromMillisecondsSinceEpoch(to, isUtc: true),
        timeZone: zone,
        quality: quality as String,
        rows: rows.map((row) => Map<String, dynamic>.from(row as Map)).toList(),
      );
      final disposition = await enqueue(epoch, batch);
      if (disposition == EnqueueResult.disabled) {
        throw StateError('collection disabled');
      }
      if (disposition == EnqueueResult.queued) queued++;
    }
    return queued;
  }
}
