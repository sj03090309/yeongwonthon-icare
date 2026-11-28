import 'design.dart';

class UsageDay {
  UsageDay(DateTime date, this.apps)
    : date = DateTime.utc(date.year, date.month, date.day);

  final DateTime date;
  final List<({String name, int? durationMs})> apps;

  int? get totalMs => totalUsageMs(apps.map((app) => app.durationMs));
}

int? totalUsageMs(Iterable<int?> durations) {
  final known = durations.nonNulls;
  if (known.isEmpty) return null;
  return known.fold<int>(0, (total, duration) => total + duration);
}

String formatUsageDuration(int? ms) {
  if (ms == null) return '시간 미확인';
  if (ms == 0) return '0분';
  final seconds = ms ~/ 1000;
  if (seconds == 0) return '1초 미만';
  final hours = seconds ~/ 3600;
  final minutes = seconds ~/ 60 % 60;
  final remainder = seconds % 60;
  return [
    if (hours != 0) '$hours시간',
    if (minutes != 0) '$minutes분',
    if (remainder != 0) '$remainder초',
  ].join(' ');
}

final demoUsageThrough = DateTime.utc(2026, 11, 28);
final demoUsageDays = [
  UsageDay(DateTime.utc(2026, 11, 27), [
    (name: Topic.game.title, durationMs: Topic.game.yesterday * 60000),
  ]),
  UsageDay(demoUsageThrough, [
    (name: Topic.game.title, durationMs: Topic.game.today * 60000),
    (name: Topic.video.title, durationMs: Topic.video.today * 60000),
  ]),
];
