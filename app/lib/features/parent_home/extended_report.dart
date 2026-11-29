import 'package:material_ui/material_ui.dart';

import 'community_connection.dart';
import 'request_failure.dart';
import 'usage_day.dart';

String _today() {
  final now = DateTime.now();
  return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
}

class ExtendedReportPage extends StatefulWidget {
  const ExtendedReportPage({
    super.key,
    required this.connection,
    required this.childId,
    required this.period,
    this.initialTopic,
  });

  final CommunityConnection connection;
  final String childId;
  final String period;
  final String? initialTopic;

  @override
  State<ExtendedReportPage> createState() => _ExtendedReportPageState();
}

class _ExtendedReportPageState extends State<ExtendedReportPage> {
  late Future<Map<String, dynamic>> report;

  @override
  void initState() {
    super.initState();
    load();
  }

  void load() {
    report = widget.connection.extendedReport(
      widget.childId,
      widget.period,
      _today(),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.initialTopic == null
            ? (widget.period == 'weekly' ? '주간 리포트' : '월간 리포트')
            : '상세 관심사 · ${widget.initialTopic}',
      ),
    ),
    body: FutureBuilder<Map<String, dynamic>>(
      future: report,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          final error = snapshot.error;
          final guidance =
              error is IcareRequestFailure &&
                  error.statusCode == 403 &&
                  error.message == '이 계정으로 현재 이용할 수 없어요.'
              ? (widget.period == 'weekly'
                    ? 'BLUE 이상 이용권과 가족 연결을 확인해 주세요.'
                    : 'GOLD 이용권과 가족 연결을 확인해 주세요.')
              : '$error';
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('리포트를 불러오지 못했어요. $guidance'),
                TextButton(
                  onPressed: () => setState(load),
                  child: const Text('다시 확인'),
                ),
              ],
            ),
          );
        }
        final data = snapshot.requireData;
        if (data['source'] != 'live') {
          return const Center(child: Text('요청한 출처의 기록을 확인할 수 없어요.'));
        }
        final coverage = data['coverage'] as Map<String, dynamic>;
        final period = data['period'] as Map<String, dynamic>;
        final observed = coverage['observedDays'] as int;
        final comparison = data['comparison'] as Map<String, dynamic>?;
        final topics = (data['topics'] as List).cast<Map<String, dynamic>>();
        final recommendations = (data['recommendations'] as List? ?? [])
            .cast<Map<String, dynamic>>();
        final limits = (data['limits'] as List).cast<String>();
        if (widget.initialTopic case final keyword?) {
          final matching = topics.where((topic) => topic['keyword'] == keyword);
          if (matching.isEmpty) {
            return const Center(child: Text('이 기간에 해당 관심사의 관측 기록이 없어요.'));
          }
          return _InterestDetail(
            topic: matching.first,
            period: period,
            coverage: coverage,
          );
        }
        final days = (data['days'] as List? ?? []).cast<Map<String, dynamic>>();
        final knownDays = days.where((day) => day['durationMs'] is int).length;
        final categories = (data['categories'] as List? ?? [])
            .cast<Map<String, dynamic>>();
        final buckets = (data['weeklyBuckets'] as List? ?? [])
            .cast<Map<String, dynamic>>();
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('${period['from']} ~ ${period['to']}'),
            Text(widget.period == 'weekly' ? '최근 7일 이동 구간' : '최근 30일 이동 구간'),
            Text(
              '관측 ${coverage['observedDays']}일 / ${coverage['expectedDays']}일',
            ),
            if (coverage['quality'] != 'complete')
              const Text('부분 관측: 기록이 없는 시간은 알 수 없어요.'),
            const SizedBox(height: 16),
            if (observed == 0)
              const Text('이 기간에 관측된 기록이 없어요.')
            else ...[
              if (data.containsKey('days') && knownDays == 0)
                const Text('관측된 이용시간을 확인할 수 없어요.')
              else ...[
                Text(
                  '관측된 이용시간 ${formatUsageDuration(data['observedDurationMs'] as int?)}',
                ),
                if (knownDays > 0)
                  Text(
                    '관측일 평균 ${formatUsageDuration((data['observedDurationMs'] as int) ~/ knownDays)} · 시간 확인 $knownDays일 기준',
                  ),
              ],
              for (final topic in topics)
                ListTile(
                  title: Text(topic['keyword'] as String),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => Scaffold(
                        appBar: AppBar(
                          title: Text('상세 관심사 · ${topic['keyword']}'),
                        ),
                        body: _InterestDetail(
                          topic: topic,
                          period: period,
                          coverage: coverage,
                        ),
                      ),
                    ),
                  ),
                  subtitle: Text(
                    '관측 ${topic['days']}일 · ${formatUsageDuration(topic['durationMs'] as int?)}${topic['score'] is num ? ' · 기간 내 상대 점수 ${topic['score']}' : ''}',
                  ),
                ),
            ],
            if (days.isNotEmpty)
              ExpansionTile(
                title: const Text('날짜별 관측 기록'),
                children: [for (final day in days) _DayRow(day: day)],
              ),
            if (categories.isNotEmpty)
              ExpansionTile(
                title: const Text('분야별 관측 이용시간'),
                children: [
                  for (final category in categories)
                    ListTile(
                      title: Text('${category['category']}'),
                      subtitle: Text(
                        formatUsageDuration(category['durationMs'] as int?),
                      ),
                    ),
                ],
              ),
            if (buckets.isNotEmpty)
              ExpansionTile(
                title: const Text('7일 단위 관측 기록'),
                children: [
                  for (final bucket in buckets)
                    ListTile(
                      title: Text('${bucket['from']} ~ ${bucket['to']}'),
                      subtitle: Text(
                        '관측 ${bucket['observedDays']}일 · ${bucket['durationMs'] == null && bucket['observedDays'] == 0 ? '기록 없음' : formatUsageDuration(bucket['durationMs'] as int?)}\n${((bucket['categories'] as List? ?? []).cast<Map<String, dynamic>>()).map((category) => '${category['category']} ${formatUsageDuration(category['durationMs'] as int?)}').join(' · ')}',
                      ),
                    ),
                ],
              ),
            if (comparison == null)
              const Text('비교할 기록이 부족해 변화를 표시할 수 없어요.')
            else ...[
              if (comparison['currentFrom'] != null &&
                  comparison['currentTo'] != null)
                Text(
                  '비교 기간 ${comparison['currentFrom']} ~ ${comparison['currentTo']} · 이전 기간 ${comparison['previousFrom']} ~ ${comparison['previousTo']}',
                ),
              Text(
                (comparison['durationDifferenceMs'] as int) == 0
                    ? '이전 기간과 관측된 이용시간이 같아요.'
                    : '이전 기간 (${comparison['previousFrom']} ~ ${comparison['previousTo']}) 대비 ${formatUsageDuration((comparison['durationDifferenceMs'] as int).abs())} ${(comparison['durationDifferenceMs'] as int) > 0 ? '증가' : '감소'}',
              ),
              if (comparison['changePercent'] is num)
                Text(
                  '이전 기간 대비 변화율 ${(comparison['changePercent'] as num).toStringAsFixed(1)}%',
                ),
            ],
            if (comparison != null)
              for (final change
                  in (comparison['topicChanges'] as List? ?? [])
                      .cast<Map<String, dynamic>>())
                Text(
                  '${change['keyword']} · 이전 기간 대비 ${formatUsageDuration((change['durationDifferenceMs'] as int).abs())} ${(change['durationDifferenceMs'] as int) > 0
                      ? '증가'
                      : (change['durationDifferenceMs'] as int) < 0
                      ? '감소'
                      : '변화 없음'}',
                ),
            if (comparison != null)
              for (final change
                  in (comparison['topicChanges'] as List? ?? [])
                      .cast<Map<String, dynamic>>())
                if (change['changePercent'] is num)
                  Text(
                    '${change['keyword']} · 이전 기간 대비 변화율 ${(change['changePercent'] as num).toStringAsFixed(1)}%',
                  ),
            if (recommendations.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text('대화와 활동 추천'),
              if (data['recommendationMode'] == 'rule_based')
                const Text('관측된 공개 주제에 따른 규칙 기반 추천'),
              for (final item in recommendations)
                ListTile(
                  title: Text(switch (item['kind']) {
                    'activity' => '함께할 활동',
                    'explore' => '더 알아보기',
                    _ => '함께 나눌 대화',
                  }),
                  subtitle: Text(item['message'] as String),
                ),
            ],
            const SizedBox(height: 16),
            for (final limit in limits) Text(limit),
          ],
        );
      },
    ),
  );
}

class _DayRow extends StatelessWidget {
  const _DayRow({required this.day});
  final Map<String, dynamic> day;

  @override
  Widget build(BuildContext context) {
    final state = day['state'];
    final label = state == 'unobserved'
        ? '기록 없음'
        : state == 'topic_unobserved'
        ? '해당 관심사 관측 없음'
        : formatUsageDuration(day['durationMs'] as int?);
    final partial = state == 'observed' && day['quality'] == 'partial';
    return ListTile(
      title: Text('${day['date']}'),
      subtitle: Text('$label${partial ? ' · 부분 관측' : ''}'),
    );
  }
}

class _InterestDetail extends StatelessWidget {
  const _InterestDetail({
    required this.topic,
    required this.period,
    required this.coverage,
  });
  final Map<String, dynamic> topic, period, coverage;

  @override
  Widget build(BuildContext context) {
    final daily = (topic['daily'] as List? ?? []).cast<Map<String, dynamic>>();
    final apps = (topic['apps'] as List? ?? []).cast<Map<String, dynamic>>();
    final sessions = topic['sessionCount'] as int?;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('관측 기간 ${period['from']} ~ ${period['to']}'),
        Text(
          '관측 ${coverage['observedDays']}일 / ${coverage['expectedDays']}일 · ${coverage['quality'] == 'complete' ? '완전 관측' : '부분 관측'}',
        ),
        Text(
          '관측 이용시간 ${formatUsageDuration(topic['durationMs'] as int?)} · 이용 ${topic['days']}일',
        ),
        if (topic['score'] is num)
          Text('기간 내 상대 점수 ${topic['score']} (확률이 아닌 상대 순위)'),
        Text(sessions == null ? '세션 수 미확정' : '관측 세션 $sessions회'),
        if (apps.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Text('관련 앱'),
          for (final app in apps)
            Text(
              '${app['name']} · ${formatUsageDuration(app['durationMs'] as int?)}',
            ),
        ],
        if (daily.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Text('날짜별 관측 기록'),
          for (final day in daily) _DayRow(day: day),
        ],
        const Text('관측 기록은 앱 안에서 본 콘텐츠나 실제 관심을 확정하지 않아요.'),
      ],
    );
  }
}

class MultiChildReportPage extends StatefulWidget {
  const MultiChildReportPage({
    super.key,
    required this.connection,
    required this.childNames,
  });
  final CommunityConnection connection;
  final Map<String, String> childNames;

  @override
  State<MultiChildReportPage> createState() => _MultiChildReportPageState();
}

class _MultiChildReportPageState extends State<MultiChildReportPage> {
  String period = 'weekly';
  late Future<Map<String, dynamic>> report;

  @override
  void initState() {
    super.initState();
    load();
  }

  void load() => report = widget.connection.multiChildReport(period, _today());

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('다자녀 심층 분석')),
    body: Column(
      children: [
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'weekly', label: Text('주간')),
            ButtonSegment(value: 'monthly', label: Text('월간')),
          ],
          selected: {period},
          onSelectionChanged: (value) => setState(() {
            period = value.single;
            load();
          }),
        ),
        Expanded(
          child: FutureBuilder<Map<String, dynamic>>(
            future: report,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                final error = snapshot.error;
                final guidance =
                    error is IcareRequestFailure && error.statusCode == 403
                    ? 'GOLD 이용권을 확인해 주세요.'
                    : '$error';
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('분석을 불러오지 못했어요. $guidance'),
                      TextButton(
                        onPressed: () => setState(load),
                        child: const Text('다시 확인'),
                      ),
                    ],
                  ),
                );
              }
              final data = snapshot.requireData;
              if (data['source'] != 'live') {
                return const Center(child: Text('요청한 출처의 기록을 확인할 수 없어요.'));
              }
              final range = data['period'] as Map<String, dynamic>;
              final children = (data['children'] as List)
                  .cast<Map<String, dynamic>>();
              final categories = (data['sharedCategories'] as List)
                  .cast<String>();
              final activities = (data['familyActivities'] as List? ?? [])
                  .cast<Map<String, dynamic>>();
              return ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text('${range['from']} ~ ${range['to']}'),
                  if (children.isEmpty) const Text('동의된 자녀의 관측 기록이 없어요.'),
                  if (widget.childNames.length == 1)
                    const Text('자녀를 추가로 연결하면 함께할 활동도 확인할 수 있어요.'),
                  for (final child in children)
                    Builder(
                      builder: (context) {
                        final id = child['childId'] as String;
                        final coverage =
                            child['coverage'] as Map<String, dynamic>;
                        final days = coverage['observedDays'] as int;
                        final topics = (child['topics'] as List)
                            .cast<Map<String, dynamic>>();
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ListTile(
                              title: Text(
                                widget.childNames[id] ??
                                    '자녀 · ${id.length <= 8 ? id : id.substring(0, 8)}',
                              ),
                              subtitle: Text(
                                days == 0
                                    ? '관측된 기록 없음'
                                    : '관측 $days일 / ${coverage['expectedDays']}일 · ${formatUsageDuration(child['observedDurationMs'] as int?)}${coverage['quality'] == 'complete' ? '' : ' · 부분 관측'}',
                              ),
                            ),
                            for (final topic in topics)
                              Padding(
                                padding: const EdgeInsets.only(left: 16),
                                child: Text(
                                  '${topic['keyword']} · ${formatUsageDuration(topic['durationMs'] as int?)}',
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  if (categories.isNotEmpty)
                    Text('공통 분야: ${categories.join(', ')}'),
                  if (activities.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    const Text('함께할 가족 활동'),
                    for (final activity in activities)
                      Text(activity['message'] as String),
                  ],
                  for (final limit in (data['limits'] as List).cast<String>())
                    Text(limit),
                ],
              );
            },
          ),
        ),
      ],
    ),
  );
}
