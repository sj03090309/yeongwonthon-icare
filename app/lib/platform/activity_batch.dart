import 'dart:convert';

import 'package:crypto/crypto.dart';

class PublicApp {
  const PublicApp(this.label, this.category);
  final String label;
  final String category;
}

class UsageBatchBuilder {
  UsageBatchBuilder({required Map<String, PublicApp> publicApps})
    : _publicApps = Map.unmodifiable({
        ...publicApps,
        'com.mojang.minecraftpe': const PublicApp('minecraft', 'game'),
        'com.roblox.client': const PublicApp('roblox', 'game'),
        'com.supercell.brawlstars': const PublicApp('brawlstars', 'game'),
        'com.google.android.apps.youtube.kids': const PublicApp(
          'youtube_kids',
          'content',
        ),
        'com.nhn.android.webtoon': const PublicApp('naver_webtoon', 'content'),
        'com.duolingo': const PublicApp('duolingo', 'education'),
        'com.google.android.youtube': const PublicApp('youtube', 'content'),
      }) {
    final labels = <String>{};
    for (final app in _publicApps.values) {
      if (app.label.isEmpty ||
          app.label.length > 200 ||
          !const {'game', 'education', 'content'}.contains(app.category) ||
          !labels.add(app.label)) {
        throw ArgumentError('invalid public application configuration');
      }
    }
  }

  final Map<String, PublicApp> _publicApps;

  Map<String, dynamic> build({
    required String deviceId,
    required String consentVersion,
    required String source,
    required DateTime fromUtc,
    required DateTime toUtc,
    required String timeZone,
    required String quality,
    required List<Map<String, dynamic>> rows,
    List<Map<String, dynamic>>? comparisonRows,
    String? comparisonUntil,
    DateTime? comparisonToUtc,
  }) {
    final from = fromUtc.toUtc();
    final to = toUtc.toUtc();
    if (deviceId.isEmpty ||
        deviceId.length > 128 ||
        consentVersion.isEmpty ||
        consentVersion.length > 100 ||
        !const {'live', 'synthetic'}.contains(source) ||
        !const {'estimated', 'partial'}.contains(quality) ||
        timeZone.isEmpty ||
        !from.isBefore(to) ||
        to.difference(from) > const Duration(days: 7)) {
      throw ArgumentError('invalid activity batch parameters');
    }
    final groups = <String, _Group>{};
    final seen = <String>{};
    for (final row in rows) {
      final date = row['localDate'];
      final appId = row['appId'];
      final duration = row['durationMs'];
      final sessions = row['sessionCount'];
      final parsed = date is String ? DateTime.tryParse(date) : null;
      if (date is! String ||
          !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) ||
          parsed == null ||
          parsed.toIso8601String().substring(0, 10) != date ||
          appId is! String ||
          appId.isEmpty ||
          duration is! int ||
          duration < 0 ||
          duration > 86400000 ||
          (sessions != null && (sessions is! int || sessions < 0))) {
        throw const FormatException('invalid usage row');
      }
      final app = _publicApps[appId];
      if (!seen.add(jsonEncode([date, appId]))) {
        throw const FormatException('duplicate application snapshot');
      }
      final key =
          '$date\u0000${app == null ? 'category:other' : 'app:${app.label}'}';
      final group = groups.putIfAbsent(key, () => _Group(date, app));
      group.add(
        duration,
        sessions as int?,
        row['nightDurationMs'],
        row['timeBands'],
      );
    }
    if (groups.length > 500) throw const FormatException('too many usage rows');
    final keys = groups.keys.toList()..sort();
    final usage = <Map<String, dynamic>>[];
    for (final key in keys) {
      final group = groups[key]!;
      if (group.duration > 86400000 ||
          group.duration > to.difference(from).inMilliseconds) {
        throw const FormatException('usage exceeds observed period');
      }
      final id = sha256
          .convert(utf8.encode(jsonEncode([deviceId, source, key])))
          .toString();
      usage.add(group.toJson(id, quality));
    }
    if (comparisonRows != null &&
        comparisonUntil != null &&
        comparisonToUtc != null) {
      final cutoff = comparisonToUtc.toUtc();
      if (from.isBefore(cutoff) &&
          !cutoff.isAfter(to) &&
          RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(comparisonUntil)) {
        final comparisonBatch = build(
          deviceId: deviceId,
          consentVersion: consentVersion,
          source: source,
          fromUtc: from,
          toUtc: cutoff,
          timeZone: timeZone,
          quality: quality,
          rows: comparisonRows,
        );
        final earlier = <String, Map<String, dynamic>>{};
        for (final item in comparisonBatch['usage'] as List) {
          final row = item as Map<String, dynamic>;
          earlier[row['id'] as String] = row;
        }
        final currentIds = usage.map((row) => row['id']).toSet();
        var valid = earlier.keys.every(currentIds.contains);
        final comparisons = <Map<String, dynamic>>[];
        for (final row in usage) {
          final prior = earlier[row['id']];
          final duration = prior?['durationMs'] as int? ?? 0;
          final night = prior == null ? 0 : prior['nightDurationMs'] as int?;
          final bands = prior == null
              ? <String, int>{}
              : prior['timeBands'] as Map?;
          final fullBands = row['timeBands'] as Map?;
          final fullNight = row['nightDurationMs'] as int?;
          if (night == null ||
              bands == null ||
              fullBands == null ||
              fullNight == null ||
              duration > (row['durationMs'] as int) ||
              night > fullNight ||
              (row['durationMs'] as int) - duration >
                  to.difference(cutoff).inMilliseconds ||
              fullNight - night > (row['durationMs'] as int) - duration ||
              bands.entries.any(
                (e) => (e.value as int) > (fullBands[e.key] as int? ?? 0),
              )) {
            valid = false;
          }
          comparisons.add({
            'until': comparisonUntil,
            'durationMs': duration,
            'nightDurationMs': night,
            'timeBands': bands,
          });
        }
        if (valid) {
          for (var i = 0; i < usage.length; i++) {
            usage[i]['comparison'] = comparisons[i];
          }
        }
      }
    }
    final payload = <String, dynamic>{
      'deviceId': deviceId,
      'source': source,
      'consentVersion': consentVersion,
      'period': {
        'from': from.toIso8601String(),
        'to': to.toIso8601String(),
        'timeZone': timeZone,
      },
      'usage': usage,
    };
    return {
      'batchId': sha256.convert(utf8.encode(jsonEncode(payload))).toString(),
      ...payload,
    };
  }
}

class _Group {
  _Group(this.date, this.app);
  final String date;
  final PublicApp? app;
  int duration = 0;
  int sessions = 0;
  int night = 0;
  bool sessionsKnown = true;
  bool nightKnown = true;
  bool bandsKnown = true;
  final bands = <String, int>{
    'morning': 0,
    'afternoon': 0,
    'evening': 0,
    'night': 0,
  };

  void add(int amount, int? count, dynamic nightValue, dynamic bandValues) {
    duration += amount;
    if (count == null) {
      sessionsKnown = false;
    } else {
      sessions += count;
    }
    if (nightValue == null) {
      nightKnown = false;
    } else if (nightValue is int && nightValue >= 0 && nightValue <= amount) {
      night += nightValue;
    } else {
      throw const FormatException('invalid night duration');
    }
    if (bandValues == null) {
      bandsKnown = false;
    } else if (bandValues is Map) {
      var total = 0;
      for (final entry in bandValues.entries) {
        if (entry.key is! String ||
            !bands.containsKey(entry.key) ||
            entry.value is! int ||
            (entry.value as int) < 0) {
          throw const FormatException('invalid time bands');
        }
        total += entry.value as int;
        bands[entry.key as String] = bands[entry.key]! + (entry.value as int);
      }
      if (total != amount) {
        throw const FormatException('invalid time band total');
      }
    } else {
      throw const FormatException('invalid time bands');
    }
  }

  Map<String, dynamic> toJson(String id, String quality) => {
    'id': id,
    'localDate': date,
    if (app != null) 'appKey': app!.label,
    'category': app?.category ?? 'other',
    'durationMs': duration,
    'sessionCount': sessionsKnown ? sessions : null,
    'nightDurationMs': nightKnown ? night : null,
    if (bandsKnown) 'timeBands': bands,
    'quality': quality,
  };
}
