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
  });

  final CommunityConnection connection;
  final String childId;
  final String period;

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
      title: Text(widget.period == 'weekly' ? '주간 리포트' : '월간 리포트'),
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
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('${period['from']} ~ ${period['to']}'),
            Text(
              '관측 ${coverage['observedDays']}일 / ${coverage['expectedDays']}일',
            ),
            if (coverage['quality'] != 'complete')
              const Text('부분 관측: 기록이 없는 시간은 알 수 없어요.'),
            const SizedBox(height: 16),
            if (observed == 0)
              const Text('이 기간에 관측된 기록이 없어요.')
            else ...[
              Text(
                '관측된 이용시간 ${formatUsageDuration(data['observedDurationMs'] as int?)}',
              ),
              for (final topic in topics)
                ListTile(
                  title: Text(topic['keyword'] as String),
                  subtitle: Text(
                    '관측 ${topic['days']}일 · ${formatUsageDuration(topic['durationMs'] as int?)}',
                  ),
                ),
            ],
            if (comparison == null)
              const Text('비교할 기록이 부족해 변화를 표시할 수 없어요.')
            else
              Text(
                (comparison['durationDifferenceMs'] as int) == 0
                    ? '이전 기간과 관측된 이용시간이 같아요.'
                    : '이전 기간 (${comparison['previousFrom']} ~ ${comparison['previousTo']}) 대비 ${formatUsageDuration((comparison['durationDifferenceMs'] as int).abs())} ${(comparison['durationDifferenceMs'] as int) > 0 ? '증가' : '감소'}',
              ),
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
            if (recommendations.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text('함께 나눌 대화'),
              for (final item in recommendations)
                Text(item['message'] as String),
            ],
            const SizedBox(height: 16),
            for (final limit in limits) Text(limit),
          ],
        );
      },
    ),
  );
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
              return ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text('${range['from']} ~ ${range['to']}'),
                  if (children.isEmpty) const Text('동의된 자녀의 관측 기록이 없어요.'),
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
