import 'package:material_ui/material_ui.dart';

import 'community_connection.dart';
import 'design.dart';
import 'extended_report.dart';
import 'home_designs.dart' show ConversationCard;
import 'recovery_notice.dart';
import 'request_failure.dart';
import 'usage_calendar.dart';
import 'usage_day.dart';

typedef _Json = Map<String, dynamic>;

String _date(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime _calendarDate(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day);

typedef _Reading = ({
  List<String> children,
  Map<String, String> childNames,
  String? child,
  _Json? data,
  IcareRequestFailure? error,
  String from,
  String to,
});

class FamilyInsights extends StatefulWidget {
  const FamilyInsights({
    super.key,
    required this.connection,
    required this.supportId,
    required this.analysis,
    required this.visible,
    required this.childId,
    required this.selectChild,
    required this.openAccount,
  });
  final CommunityConnection connection;
  final String? supportId, childId;
  final bool analysis, visible;
  final ValueChanged<String> selectChild;
  final VoidCallback openAccount;

  @override
  State<FamilyInsights> createState() => _FamilyInsightsState();
}

class _FamilyInsightsState extends State<FamilyInsights>
    with WidgetsBindingObserver {
  Future<_Reading>? reading;
  Future<_Reading>? _pendingRead;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    reload();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didUpdateWidget(FamilyInsights old) {
    super.didUpdateWidget(old);
    if (old.supportId != widget.supportId ||
        old.childId != widget.childId ||
        old.connection != widget.connection ||
        old.analysis != widget.analysis) {
      reading = null;
      reload();
    } else if (!old.visible && widget.visible) {
      reload();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.visible) setState(reload);
  }

  void reload() {
    final account = widget.supportId;
    if (!widget.visible || account == null) {
      reading = null;
      return;
    }
    if (!androidRecoveryEnabled) {
      reading = load(
        widget.connection,
        account,
        widget.childId,
        widget.analysis,
      );
      return;
    }
    if (reading != null && identical(reading, _pendingRead)) return;
    late final Future<_Reading> request;
    request = load(widget.connection, account, widget.childId, widget.analysis)
        .whenComplete(() {
          if (identical(_pendingRead, request)) _pendingRead = null;
        });
    reading = _pendingRead = request;
  }

  Future<void> retryReading() async {
    setState(reload);
    try {
      await reading;
    } catch (_) {
      // The FutureBuilder displays the request failure.
    }
  }

  Future<_Reading> load(
    CommunityConnection api,
    String account,
    String? preferred,
    bool analysis,
  ) async {
    final today = DateTime.now();
    final from = _date(DateTime(today.year, today.month, today.day - 6));
    final to = _date(today);
    final me = await api.profile();
    if (api.supportId != account || me['id'] != account) {
      throw androidRecoveryEnabled
          ? const IcareRequestFailure('계정이 변경됐어요. 다시 로그인해 주세요.')
          : const FormatException('계정이 변경됐어요. 다시 로그인해 주세요.');
    }
    final entries = (me['children'] as List).cast<_Json>();
    final children = entries.map((c) => c['id'] as String).toList();
    final childNames = <String, String>{
      for (final entry in entries)
        if (entry['displayName'] is String &&
            (entry['displayName'] as String).trim().isNotEmpty)
          entry['id'] as String: (entry['displayName'] as String).trim(),
    };
    final child = children.contains(preferred)
        ? preferred
        : children.firstOrNull;
    _Json? data;
    IcareRequestFailure? error;
    if (child != null) {
      try {
        data = analysis
            ? await api.usage(child, from, to)
            : await api.latestReport(child);
        if (data['source'] != 'live') {
          data = null;
          error = const IcareRequestFailure('요청한 출처의 기록을 확인할 수 없어요.');
        }
      } catch (e) {
        error = IcareRequestFailure.from(e);
      }
    }
    return (
      children: children,
      childNames: childNames,
      child: child,
      data: data,
      error: error,
      from: from,
      to: to,
    );
  }

  String childLabel(String id) =>
      '자녀 · ${id.length <= 8 ? id : id.substring(0, 8)}';

  @override
  Widget build(BuildContext context) {
    final analysis = widget.analysis;
    return ListView(
      key: PageStorageKey(analysis ? 'family-analysis' : 'family-home'),
      primary: false,
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 110),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                analysis ? '분석' : '아이의 오늘',
                style: lettering(28, weight: FontWeight.w800),
              ),
            ),
            if (widget.supportId != null)
              IconButton(
                tooltip: '새로고침',
                onPressed: androidRecoveryEnabled
                    ? retryReading
                    : () => setState(reload),
                icon: const Icon(Icons.refresh),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (widget.supportId == null) ...[
          if (widget.connection.restoreFailure case final failure?)
            RecoveryNotice.forFailure(
              failure,
              title: '연결된 계정을 확인하지 못했어요',
              onRetry: widget.connection.retryRestore,
            )
          else
            Text(
              analysis
                  ? '자녀의 이용 기록을 확인하려면 로그인하세요.'
                  : '로그인하면 연결한 자녀의 관심사 리포트를 볼 수 있어요.',
              style: lettering(15),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: widget.openAccount,
              child: const Text('내 정보에서 로그인'),
            ),
          ),
        ] else if (reading != null)
          FutureBuilder<_Reading>(
            key: ValueKey((
              widget.connection,
              widget.supportId,
              widget.childId,
              analysis,
            )),
            future: reading,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done &&
                  !snap.hasData &&
                  (!androidRecoveryEnabled || !snap.hasError)) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snap.hasError) {
                return androidRecoveryEnabled
                    ? RecoveryNotice.forFailure(
                        IcareRequestFailure.from(snap.error!),
                        title: '가족 정보를 불러오지 못했어요',
                        onRetry: retryReading,
                      )
                    : Text(snap.error.toString(), style: lettering(15));
              }
              final result = snap.requireData;
              if (result.child == null) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '아직 연결된 자녀가 없어요.',
                      style: lettering(18, weight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '내 정보에서 연결 코드를 발급해 자녀 기기와 연결하세요.',
                      style: lettering(15),
                    ),
                    TextButton(
                      onPressed: widget.openAccount,
                      child: const Text('내 정보 열기'),
                    ),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (result.children.length > 1)
                    DropdownButton<String>(
                      isExpanded: true,
                      value: result.child,
                      items: [
                        for (final id in result.children)
                          DropdownMenuItem(
                            value: id,
                            child: Text(
                              result.childNames[id] ?? childLabel(id),
                            ),
                          ),
                      ],
                      onChanged: (id) {
                        if (id != null) widget.selectChild(id);
                      },
                    )
                  else
                    Text(
                      result.childNames[result.child!] ??
                          childLabel(result.child!),
                      style: lettering(14, color: Palette.muted),
                    ),
                  const SizedBox(height: 15),
                  if (result.error case final failure?)
                    if (androidRecoveryEnabled)
                      RecoveryNotice.forFailure(
                        failure,
                        title: analysis ? '이용 기록을 불러오지 못했어요' : '리포트를 불러오지 못했어요',
                        onRetry: retryReading,
                      )
                    else
                      Text(failure.message, style: lettering(15))
                  else if (analysis)
                    _Usage(result.data!, from: result.from, to: result.to)
                  else
                    _Report(
                      result.data!,
                      key: ValueKey(result.child),
                      onRetry: retryReading,
                    ),
                  if (analysis)
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final period in ['weekly', 'monthly'])
                          TextButton(
                            onPressed: () => Navigator.of(context).push<void>(
                              MaterialPageRoute(
                                builder: (_) => ExtendedReportPage(
                                  connection: widget.connection,
                                  childId: result.child!,
                                  period: period,
                                ),
                              ),
                            ),
                            child: Text(
                              period == 'weekly' ? '주간 리포트' : '월간 리포트',
                            ),
                          ),
                        if (result.children.length > 1)
                          TextButton(
                            onPressed: () => Navigator.of(context).push<void>(
                              MaterialPageRoute(
                                builder: (_) => MultiChildReportPage(
                                  connection: widget.connection,
                                  childNames: result.childNames,
                                ),
                              ),
                            ),
                            child: const Text('다자녀 심층 분석'),
                          ),
                      ],
                    ),
                  if (analysis)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (_) => _GoalDialog(
                            connection: widget.connection,
                            childId: result.child!,
                          ),
                        ),
                        child: const Text('사용 목표'),
                      ),
                    ),
                ],
              );
            },
          ),
      ],
    );
  }
}

class _GoalDialog extends StatefulWidget {
  const _GoalDialog({required this.connection, required this.childId});
  final CommunityConnection connection;
  final String childId;

  @override
  State<_GoalDialog> createState() => _GoalDialogState();
}

class _GoalDialogState extends State<_GoalDialog> {
  final minutes = TextEditingController();
  bool busy = true;
  bool loaded = false;
  String? message;
  IcareRequestFailure? failure;

  String get path =>
      'children/${Uri.encodeComponent(widget.childId)}/usage-goals';

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      message = null;
      if (!androidRecoveryEnabled) failure = null;
    });
    try {
      final result = await widget.connection.get(path);
      final goals = (result['goals'] as List).cast<_Json>();
      final total = goals.where((goal) => goal['appKey'] == null);
      if (!mounted) return;
      if (total.isNotEmpty) {
        minutes.text = '${(total.first['dailyLimitMs'] as num) ~/ 60000}';
      }
      loaded = true;
      failure = null;
    } catch (error) {
      if (mounted) failure = IcareRequestFailure.from(error);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    final value = int.tryParse(minutes.text);
    if (value == null || value < 0 || value > 1440) {
      setState(() {
        failure = null;
        message = '0분부터 1440분까지 입력해 주세요.';
      });
      return;
    }
    setState(() {
      busy = true;
      message = null;
      failure = null;
    });
    try {
      await widget.connection.put(path, {'dailyLimitMs': value * 60000});
      if (mounted) message = '목표를 저장했어요. 기기에서 자동으로 제한하지 않아요.';
    } catch (error) {
      if (mounted) failure = IcareRequestFailure.from(error);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    minutes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('하루 사용 목표'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('목표는 확인용이에요.\n기기 사용을 자동으로 제한하지 않아요.'),
          TextField(
            controller: minutes,
            enabled: !busy && loaded,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: '하루 목표 (분)'),
          ),
          if (message != null) Text(message!),
          if (failure case final problem?)
            if (androidRecoveryEnabled)
              RecoveryNotice.forFailure(
                problem,
                title: loaded ? '사용 목표를 저장하지 못했어요' : '사용 목표를 불러오지 못했어요',
                onRetry: loaded ? null : load,
              )
            else
              Text(problem.message),
          if (!androidRecoveryEnabled && !loaded && !busy)
            TextButton(onPressed: load, child: const Text('다시 확인')),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('닫기'),
      ),
      FilledButton(
        onPressed: busy || !loaded ? null : save,
        child: const Text('목표 저장'),
      ),
    ],
  );
}

class _Report extends StatelessWidget {
  const _Report(this.data, {super.key, required this.onRetry});
  final _Json data;
  final Future<void> Function() onRetry;

  String statusText(String? status) => switch (status) {
    'empty' => '아직 도착한 리포트가 없어요.',
    'pending' => '이용 기록을 분석하고 있어요.',
    'insufficient' => '관심사를 정리하기에 이용 기록이 아직 부족해요.',
    'limited' || 'rate_limited' => '생성 한도에 도달했어요. 잠시 후 다시 확인하세요.',
    'error' || 'failed' => '리포트를 만들지 못했어요. 잠시 후 다시 확인하세요.',
    _ => '현재 리포트 상태를 확인할 수 없어요.',
  };
  @override
  Widget build(BuildContext context) {
    final status = data['status'] as String?;
    final generated = DateTime.tryParse(data['generatedAt'] as String? ?? '')
        ?.toLocal();
    final period = data['period'] as _Json?;
    final refresh = data['refreshStatus'] as String?;
    final stale = data['stale'] == true;
    final failed =
        androidRecoveryEnabled && (status == 'error' || status == 'failed');
    final refreshFailed =
        androidRecoveryEnabled &&
        stale &&
        (refresh == 'error' || refresh == 'failed');
    final contextLine = [
      if (generated != null)
        '${stale ? '이전 리포트' : '갱신'} ${_date(generated)} '
            '${generated.hour.toString().padLeft(2, '0')}:${generated.minute.toString().padLeft(2, '0')}',
      if (period != null) '관측 ${period['from']} ~ ${period['to']}',
    ].join(' · ');
    final interests = (data['interests'] as List? ?? []).cast<_Json>();
    final questions = (data['actions'] as List? ?? [])
        .cast<_Json>()
        .where((a) => a['kind'] == 'conversation')
        .map((a) => a['title'] as String)
        .where((s) => s.trim().isNotEmpty);
    final situation = (data['situation'] as _Json?)?['message'] as String?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('요즘 관심사', style: lettering(18, weight: FontWeight.w700)),
        if (stale && contextLine.isNotEmpty)
          Text(contextLine, style: lettering(13, color: Palette.muted)),
        if (failed || refreshFailed) ...[
          const SizedBox(height: 8),
          RecoveryNotice(
            kind: RecoveryKind.unexpected,
            title: '리포트를 만들지 못했어요',
            message: refreshFailed
                ? '이전 리포트를 표시하고 있어요. 잠시 후 다시 확인해 주세요.'
                : '잠시 후 다시 확인해 주세요.',
            onRetry: onRetry,
            retryLabel: '다시 확인',
            retryingLabel: '확인 중…',
          ),
        ] else if (status != 'ready')
          Text(statusText(status), style: lettering(16)),
        if (stale && refresh != null && refresh != status && !refreshFailed)
          Text(statusText(refresh), style: lettering(14, color: Palette.muted)),
        if (interests.isNotEmpty) ...[
          const SizedBox(height: 8),
          Material(
            color: Palette.white,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var index = 0; index < interests.length; index++) ...[
                  if (index > 0)
                    const Divider(height: 1, indent: 16, endIndent: 16),
                  ExpansionTile(
                    key: PageStorageKey((key, interests[index]['keyword'])),
                    title: Text(
                      interests[index]['keyword'] as String,
                      style: lettering(
                        index == 0 ? 19 : 16,
                        weight: index == 0 ? FontWeight.w700 : FontWeight.w600,
                      ),
                    ),
                    shape: const Border(),
                    collapsedShape: const Border(),
                    expansionAnimationStyle:
                        MediaQuery.disableAnimationsOf(context)
                        ? AnimationStyle.noAnimation
                        : const AnimationStyle(
                            duration: Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                          ),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    expandedAlignment: Alignment.centerLeft,
                    children: [
                      KoreanText(
                        interests[index]['description'] as String,
                        style: lettering(15, color: Palette.muted),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
        if (questions.isNotEmpty) ...[
          const SizedBox(height: 20),
          ConversationCard(question: questions.first),
        ],
        if (!stale && contextLine.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(contextLine, style: lettering(13, color: Palette.muted)),
        ],
        if (situation != null && situation.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: KoreanText(
              situation,
              style: lettering(14, color: Palette.muted),
            ),
          ),
      ],
    );
  }
}

class _Usage extends StatelessWidget {
  const _Usage(this.data, {required this.from, required this.to});
  final _Json data;
  final String from, to;

  @override
  Widget build(BuildContext context) {
    final first = _calendarDate(DateTime.parse(from));
    final last = _calendarDate(DateTime.parse(to));
    final byDay = <DateTime, List<({String name, int? durationMs})>>{};
    for (final item in (data['usage'] as List).cast<_Json>()) {
      final parsed = DateTime.tryParse(item['localDate'] as String? ?? '');
      if (parsed == null) continue;
      final date = _calendarDate(parsed);
      if (date.isBefore(first) || date.isAfter(last)) continue;
      final app = item['appKey'] as String?;
      (byDay[date] ??= []).add((
        name: app?.isNotEmpty == true
            ? app!
            : item['category'] == 'other'
            ? '기타'
            : item['category'] as String,
        durationMs: item['durationMs'] as int?,
      ));
    }
    final days = [
      for (final day in byDay.entries) UsageDay(day.key, day.value),
    ];
    final total = totalUsageMs(days.map((day) => day.totalMs));
    return Material(
      color: Palette.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => UsageCalendarPage(
              days: days,
              from: first,
              through: last,
              sourceLabel: '실사용 기록',
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '최근 7일 이용 기록',
                      style: lettering(15, weight: FontWeight.w700),
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 21,
                    color: Palette.muted,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (days.isEmpty)
                Text('이 기간에 수신한 이용 기록이 없어요.', style: lettering(16))
              else ...[
                Text(
                  formatUsageDuration(total),
                  style: lettering(
                    total == null ? 19 : 29,
                    weight: FontWeight.w700,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '기록 ${days.length}일 · ${first.month}월 ${first.day}일–${last.month}월 ${last.day}일',
                  style: lettering(13, color: Palette.muted),
                ),
                const SizedBox(height: 12),
                _WeekUsageBars(first: first, last: last, days: days),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _WeekUsageBars extends StatelessWidget {
  const _WeekUsageBars({
    required this.first,
    required this.last,
    required this.days,
  });

  final DateTime first, last;
  final List<UsageDay> days;

  @override
  Widget build(BuildContext context) {
    final totals = {for (final day in days) day.date: day.totalMs};
    final peak = totals.values.nonNulls.fold(
      0,
      (peak, value) => value > peak ? value : peak,
    );
    const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
    return Row(
      children: [
        for (
          var date = first;
          !date.isAfter(last);
          date = date.add(const Duration(days: 1))
        )
          Expanded(
            child: Semantics(
              label:
                  '${date.month}월 ${date.day}일, '
                  '${totals.containsKey(date) ? formatUsageDuration(totals[date]) : '기록 없음'}',
              excludeSemantics: true,
              child: Column(
                children: [
                  SizedBox(
                    height: 32,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Container(
                        height: totals[date] == null || peak == 0
                            ? 2
                            : (32 * totals[date]! / peak).clamp(2.0, 32.0),
                        width: 15,
                        decoration: BoxDecoration(
                          color: totals[date] == null
                              ? Palette.line
                              : Palette.brand,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    weekdays[date.weekday - 1],
                    style: lettering(11, color: Palette.muted),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
