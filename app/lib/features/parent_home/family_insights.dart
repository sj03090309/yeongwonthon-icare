import 'package:material_ui/material_ui.dart';

import '../billing/billing_data.dart';
import 'community_connection.dart';
import 'app_policy_page.dart';
import 'design.dart';
import 'extended_report.dart';
import 'goal_duration_picker.dart';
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
    this.openAnalysis,
  });
  final CommunityConnection connection;
  final String? supportId, childId;
  final bool analysis, visible;
  final ValueChanged<String> selectChild;
  final VoidCallback openAccount;
  final VoidCallback? openAnalysis;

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

  Widget _reportActions(_Reading result) {
    final child = result.child;
    final billing = widget.connection.billing;
    if (child == null || billing == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: billing,
      builder: (context, _) {
        final subscription = billing.subscription;
        bool unlocked(BillingBenefit benefit) =>
            subscription?.availableBenefits.contains(benefit) == true &&
            subscription?.entitlements.contains(benefit) == true;

        return Wrap(
          spacing: 8,
          children: [
            for (final (period, label, benefit, tier) in const [
              ('weekly', '주간 리포트', BillingBenefit.weeklyReport, 'BLUE 이상'),
              ('monthly', '월간 리포트', BillingBenefit.monthlyReport, 'GOLD'),
            ])
              TextButton(
                onPressed: unlocked(benefit)
                    ? () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => ExtendedReportPage(
                            connection: widget.connection,
                            childId: child,
                            period: period,
                          ),
                        ),
                      )
                    : null,
                child: Text(unlocked(benefit) ? label : '$label · $tier'),
              ),
            if (result.children.length > 1)
              TextButton(
                onPressed: unlocked(BillingBenefit.multiChildAnalysis)
                    ? () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => MultiChildReportPage(
                            connection: widget.connection,
                            childNames: result.childNames,
                          ),
                        ),
                      )
                    : null,
                child: Text(
                  unlocked(BillingBenefit.multiChildAnalysis)
                      ? '다자녀 심층 분석'
                      : '다자녀 심층 분석 · GOLD',
                ),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Palette.of(context);
    final analysis = widget.analysis;
    return ListView(
      key: PageStorageKey(analysis ? 'family-analysis' : 'family-home'),
      primary: false,
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 110),
      children: [
        IcareScreenHeading(
          analysis ? '분석' : '아이의 오늘',
          action: widget.supportId == null
              ? null
              : IconButton(
                  tooltip: '새로고침',
                  onPressed: androidRecoveryEnabled
                      ? retryReading
                      : () => setState(reload),
                  icon: const Icon(Icons.refresh_rounded),
                ),
        ),
        const SizedBox(height: 16),
        if (widget.supportId == null) ...[
          if (widget.connection.restoreFailure case final failure?) ...[
            RecoveryNotice.forFailure(
              failure,
              title: '연결된 계정을 확인하지 못했어요',
              onRetry: widget.connection.retryRestore,
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: widget.openAccount,
                child: const Text('내 정보에서 로그인'),
              ),
            ),
          ] else
            _InsightsNotice(
              title: '보호자 계정으로 시작하기',
              body: analysis
                  ? '자녀의 이용 기록을 확인하려면 로그인하세요.'
                  : '로그인하면 연결한 자녀의 관심사 리포트를 볼 수 있어요.',
              action: '내 정보에서 로그인',
              onTap: widget.openAccount,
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
                    : _InsightsNotice(
                        title: '가족 정보를 불러오지 못했어요.',
                        body: snap.error.toString(),
                        action: '다시 불러오기',
                        onTap: retryReading,
                      );
              }
              final result = snap.requireData;
              if (result.child == null) {
                return _InsightsNotice(
                  title: '아직 연결된 자녀가 없어요.',
                  body: '내 정보에서 연결 코드를 발급한 뒤 자녀 기기에서 입력해 주세요.',
                  action: '내 정보 열기',
                  onTap: widget.openAccount,
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (result.children.length > 1)
                    IcareInsetGroup(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: DropdownButton<String>(
                            isExpanded: true,
                            value: result.child,
                            underline: const SizedBox.shrink(),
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
                          ),
                        ),
                      ],
                    )
                  else
                    Text(
                      result.childNames[result.child!] ??
                          childLabel(result.child!),
                      style: lettering(
                        15,
                        weight: FontWeight.w600,
                        color: colors.muted,
                      ),
                    ),
                  const SizedBox(height: 18),
                  if (result.error case final failure?)
                    if (androidRecoveryEnabled)
                      RecoveryNotice.forFailure(
                        failure,
                        title: analysis ? '이용 기록을 불러오지 못했어요' : '리포트를 불러오지 못했어요',
                        onRetry: retryReading,
                      )
                    else
                      _InsightsNotice(
                        title: analysis
                            ? '이용 기록을 확인할 수 없어요.'
                            : '리포트를 확인할 수 없어요.',
                        body: failure.message,
                        action: '다시 불러오기',
                        onTap: retryReading,
                      )
                  else if (analysis)
                    _Usage(result.data!, from: result.from, to: result.to)
                  else
                    _Report(
                      result.data!,
                      key: ValueKey(result.child),
                      openAnalysis: widget.openAnalysis,
                      openInterest: (keyword) =>
                          Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) => ExtendedReportPage(
                                connection: widget.connection,
                                childId: result.child!,
                                period: 'weekly',
                                initialTopic: keyword,
                              ),
                            ),
                          ),
                      onRetry: retryReading,
                    ),
                  if (analysis) ...[
                    const SizedBox(height: 18),
                    IcareInsetGroup(
                      children: [
                        IcareInsetAction(
                          icon: Icons.apps,
                          title: '앱 사용 관리',
                          subtitle: '자녀 기기의 앱별 사용 정책을 설정해요.',
                          onTap: () => Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) => AppPolicyPage(
                                connection: widget.connection,
                                childId: result.child!,
                                usage:
                                    result.data?['usage'] as List? ?? const [],
                              ),
                            ),
                          ),
                        ),
                        IcareInsetAction(
                          icon: Icons.flag_outlined,
                          title: '사용 목표',
                          subtitle: '하루 사용시간을 정하고 함께 확인해요.',
                          onTap: () => showModalBottomSheet<void>(
                            context: context,
                            useSafeArea: true,
                            showDragHandle: true,
                            isScrollControlled: true,
                            backgroundColor: colors.white,
                            shape: const RoundedRectangleBorder(
                              borderRadius: BorderRadius.vertical(
                                top: Radius.circular(28),
                              ),
                            ),
                            sheetAnimationStyle:
                                MediaQuery.disableAnimationsOf(context)
                                ? AnimationStyle.noAnimation
                                : null,
                            builder: (_) => _GoalDialog(
                              connection: widget.connection,
                              childId: result.child!,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (analysis) _reportActions(result),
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
  int initialMinutes = 0;
  int? selectedMinutes;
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
        initialMinutes = ((total.first['dailyLimitMs'] as num) ~/ 60000).clamp(
          0,
          1440,
        );
      }
      selectedMinutes = initialMinutes;
      loaded = true;
      failure = null;
    } catch (error) {
      if (mounted) failure = IcareRequestFailure.from(error);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    final value = selectedMinutes;
    if (!loaded || busy || value == null) return;
    setState(() {
      busy = true;
      message = null;
      failure = null;
    });
    try {
      await widget.connection.put(path, {'dailyLimitMs': value * 60000});
      if (mounted) message = '목표를 저장했어요.';
    } catch (error) {
      if (mounted) failure = IcareRequestFailure.from(error);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        24,
        0,
        24,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              '하루 사용 목표',
              style: lettering(24, weight: FontWeight.w800),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '기기 사용을 자동으로 제한하지 않아요.',
            style: lettering(15, color: Palette.of(context).muted),
          ),
          const SizedBox(height: 18),
          if (loaded) ...[
            GoalDurationPicker(
              initialMinutes: initialMinutes,
              enabled: !busy,
              onSelection: (value) {
                if (busy || value == selectedMinutes) return;
                setState(() {
                  selectedMinutes = value;
                  message = null;
                  failure = null;
                });
              },
            ),
            const SizedBox(height: 8),
            Text(
              switch (selectedMinutes) {
                final value? =>
                  '선택한 목표 · ${formatUsageDuration(value * 60000)}',
                null => '시간 고르는 중',
              },
              textAlign: TextAlign.center,
              style: lettering(14, color: Palette.of(context).muted),
            ),
          ] else if (busy && failure == null)
            const Center(child: CircularProgressIndicator()),
          if (message case final feedback?)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Semantics(liveRegion: true, child: Text(feedback)),
            ),
          if (failure case final problem?)
            if (androidRecoveryEnabled)
              Padding(
                padding: EdgeInsets.only(top: loaded ? 12 : 0),
                child: RecoveryNotice.forFailure(
                  problem,
                  title: loaded ? '사용 목표를 저장하지 못했어요' : '사용 목표를 불러오지 못했어요',
                  onRetry: loaded ? null : load,
                  retryLabel: '다시 확인',
                  retryingLabel: '확인 중…',
                ),
              )
            else
              Text(problem.message),
          if (!androidRecoveryEnabled && !loaded && !busy)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(onPressed: load, child: const Text('다시 확인')),
            ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: busy || selectedMinutes == null ? null : save,
            child: const Text('목표 저장'),
          ),
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: const Text('닫기'),
          ),
        ],
      ),
    ),
  );
}

class _InsightsNotice extends StatelessWidget {
  const _InsightsNotice({
    required this.title,
    this.body,
    this.action,
    this.onTap,
  });

  final String title;
  final String? body, action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => IcareInsetGroup(
    children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: lettering(18, weight: FontWeight.w700)),
            if (body case final message?) ...[
              const SizedBox(height: 5),
              KoreanText(
                message,
                style: lettering(15, color: Palette.of(context).muted),
              ),
            ],
          ],
        ),
      ),
      if (action case final label?)
        IcareInsetAction(
          icon: Icons.arrow_forward_rounded,
          title: label,
          onTap: onTap,
        ),
    ],
  );
}

class _Report extends StatelessWidget {
  const _Report(
    this.data, {
    super.key,
    this.openAnalysis,
    this.openInterest,
    required this.onRetry,
  });
  final _Json data;
  final VoidCallback? openAnalysis;
  final void Function(String)? openInterest;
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
    final colors = Palette.of(context);
    final status = data['status'] as String?;
    final generated = DateTime.tryParse(data['generatedAt'] as String? ?? '')
        ?.toLocal();
    final period = data['period'] as _Json?;
    final refresh = data['refreshStatus'] as String?;
    final stale = data['stale'] == true;
    final coverage = data['coverage'] as _Json?;
    final observedDays = coverage?['days'];
    final situation = data['situation'] as _Json?;
    final observation = (situation?['message'] as String?)?.trim() ?? '';
    final needsBaseline = situation?['kind'] == 'insufficient_baseline';
    final failed =
        androidRecoveryEnabled && (status == 'error' || status == 'failed');
    final refreshFailed =
        androidRecoveryEnabled &&
        stale &&
        (refresh == 'error' || refresh == 'failed');
    final contextNotes = [
      if (period?['from'] is String && period?['to'] is String)
        '관측 기간  ${period!['from']} ~ ${period['to']}',
      if (observedDays is int && observedDays > 0) '기록이 있는 날  $observedDays일',
      if (generated != null)
        '${stale ? '이전 리포트 생성' : '마지막 업데이트'}  ${_date(generated)} '
            '${generated.hour.toString().padLeft(2, '0')}:${generated.minute.toString().padLeft(2, '0')}',
      if (needsBaseline && observation.isNotEmpty) observation,
      ...(data['limits'] as List? ?? []).whereType<String>(),
    ];
    final interests = (data['interests'] as List? ?? []).cast<_Json>();
    final questions = (data['actions'] as List? ?? [])
        .cast<_Json>()
        .where((a) => a['kind'] == 'conversation')
        .map((a) => a['title'] as String)
        .where((s) => s.trim().isNotEmpty);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (failed || refreshFailed) ...[
          RecoveryNotice(
            kind: RecoveryKind.unexpected,
            title: '리포트를 만들지 못했어요',
            message: stale
                ? '이전 리포트를 표시하고 있어요. 잠시 후 다시 확인해 주세요.'
                : '잠시 후 다시 확인해 주세요.',
            onRetry: onRetry,
            retryLabel: '다시 확인',
            retryingLabel: '확인 중…',
          ),
          const SizedBox(height: 16),
        ] else if (status != 'ready' || stale) ...[
          _InsightsNotice(
            title: stale ? '이전 리포트를 보고 있어요.' : statusText(status),
            body: stale && refresh != null && refresh != status
                ? statusText(refresh)
                : null,
          ),
          const SizedBox(height: 16),
        ],
        if (interests.isNotEmpty) ...[
          Text('요즘 관심사', style: lettering(19, weight: FontWeight.w700)),
          const SizedBox(height: 7),
          IcareInsetGroup(
            children: [
              for (var index = 0; index < interests.length; index++)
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
                      style: lettering(15, color: colors.muted),
                    ),
                    if (openInterest != null)
                      TextButton(
                        onPressed: () => openInterest!(
                          interests[index]['keyword'] as String,
                        ),
                        child: const Text('상세 관심사 보기'),
                      ),
                  ],
                ),
            ],
          ),
        ],
        if (questions.isNotEmpty) ...[
          if (interests.isNotEmpty) const SizedBox(height: 18),
          ConversationCard(question: questions.first),
        ],
        if (!needsBaseline && observation.isNotEmpty) ...[
          const SizedBox(height: 18),
          _InsightsNotice(title: '기록에서 확인한 내용', body: observation),
        ],
        if (contextNotes.isNotEmpty ||
            (status == 'ready' && openAnalysis != null)) ...[
          const SizedBox(height: 18),
          IcareInsetGroup(
            children: [
              if (status == 'ready' && openAnalysis != null)
                IcareInsetAction(
                  icon: Icons.bar_chart_rounded,
                  title: '이용 기록 보기',
                  onTap: openAnalysis,
                ),
              if (contextNotes.isNotEmpty)
                ExpansionTile(
                  key: PageStorageKey((key, 'report-scope')),
                  title: Text(
                    '리포트의 관측 범위',
                    style: lettering(16, weight: FontWeight.w700),
                  ),
                  expansionAnimationStyle:
                      MediaQuery.disableAnimationsOf(context)
                      ? AnimationStyle.noAnimation
                      : null,
                  shape: const Border(),
                  collapsedShape: const Border(),
                  expandedAlignment: Alignment.centerLeft,
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final note in contextNotes)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 5),
                            child: KoreanText(
                              note,
                              style: lettering(14, color: colors.muted),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
            ],
          ),
        ],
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
    final colors = Palette.of(context);
    final first = _calendarDate(DateTime.parse(from));
    final last = _calendarDate(DateTime.parse(to));
    final byDay = <DateTime, List<({String name, int? durationMs})>>{};
    for (final item in (data['usage'] as List).cast<_Json>()) {
      final parsed = DateTime.tryParse(item['localDate'] as String? ?? '');
      if (parsed == null) continue;
      final date = _calendarDate(parsed);
      if (date.isBefore(first) || date.isAfter(last)) continue;
      final app = item['appName'] as String?;
      final category = item['category'] as String?;
      (byDay[date] ??= []).add((
        name: app?.isNotEmpty == true
            ? app!
            : const {
                    'game': '게임',
                    'audio': '음악·오디오',
                    'video': '영상',
                    'image': '사진·이미지',
                    'social': '소셜',
                    'news': '뉴스',
                    'maps': '지도',
                    'productivity': '생산성',
                    'accessibility': '접근성',
                    'other': '기타',
                  }[category] ??
                  category ??
                  '기타',
        durationMs: item['durationMs'] as int?,
      ));
    }
    final days = [
      for (final day in byDay.entries) UsageDay(day.key, day.value),
    ];
    final totals = {for (final day in days) day.date: day.totalMs};
    final total = totalUsageMs(totals.values);
    final measured = {
      for (final entry in totals.entries) entry.key: ?entry.value,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: colors.white,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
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
              padding: const EdgeInsets.fromLTRB(16, 15, 16, 17),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '최근 7일 이용 기록',
                    style: lettering(16, weight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  if (days.isEmpty)
                    Text(
                      '이 기간에 수신한 이용 기록이 없어요.',
                      style: lettering(16, color: colors.muted),
                    )
                  else ...[
                    Text(
                      formatUsageDuration(total),
                      style: lettering(
                        total == null ? 19 : 32,
                        weight: FontWeight.w700,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '기록 ${days.length}일 · ${first.month}월 ${first.day}일–${last.month}월 ${last.day}일',
                      style: lettering(13, color: colors.muted),
                    ),
                    const SizedBox(height: 14),
                    _WeekUsageBars(first: first, last: last, totals: totals),
                  ],
                  const SizedBox(height: 12),
                  Divider(height: 1, color: colors.line),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Icon(
                        Icons.calendar_today_outlined,
                        size: 16,
                        color: colors.forest,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '날짜별 기록 보기',
                          style: lettering(
                            14,
                            weight: FontWeight.w600,
                            color: colors.forest,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: colors.muted,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        if (measured.length > 1 && total != null && total > 0)
          _WeekUsageSummary(
            days: measured,
            total: total,
            recordedDays: days.length,
          ),
      ],
    );
  }
}

class _WeekUsageSummary extends StatelessWidget {
  const _WeekUsageSummary({
    required this.days,
    required this.total,
    required this.recordedDays,
  });

  final Map<DateTime, int> days;
  final int total, recordedDays;

  @override
  Widget build(BuildContext context) {
    final colors = Palette.of(context);
    final longest = days.entries.reduce((a, b) {
      final byDuration = a.value.compareTo(b.value);
      return byDuration > 0 || (byDuration == 0 && a.key.isAfter(b.key))
          ? a
          : b;
    });
    final average = total ~/ days.length;
    const minute = Duration.millisecondsPerMinute;
    final displayedAverage = average < minute
        ? average
        : (average / minute).round() * minute;
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text('기록 요약', style: lettering(18, weight: FontWeight.w700)),
          ),
          const SizedBox(height: 8),
          IcareInsetGroup(
            children: [
              _summaryRow(
                colors.muted,
                '기록일 평균',
                formatUsageDuration(displayedAverage),
                note: recordedDays == days.length
                    ? null
                    : '시간이 확인된 ${days.length}일 기준',
              ),
              _summaryRow(
                colors.muted,
                '가장 길게 이용한 날',
                '${longest.key.month}월 ${longest.key.day}일',
                detail: longest.value == total
                    ? null
                    : formatUsageDuration(longest.value),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _summaryRow(
    Color muted,
    String label,
    String value, {
    String? note,
    String? detail,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 3,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: lettering(15, weight: FontWeight.w600)),
              if (note != null) ...[
                const SizedBox(height: 2),
                Text(note, style: lettering(13, color: muted)),
              ],
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 2,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                value,
                textAlign: TextAlign.end,
                style: lettering(15, weight: FontWeight.w700),
              ),
              if (detail != null)
                Text(
                  detail,
                  textAlign: TextAlign.end,
                  style: lettering(13, color: muted),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _WeekUsageBars extends StatelessWidget {
  const _WeekUsageBars({
    required this.first,
    required this.last,
    required this.totals,
  });

  final DateTime first, last;
  final Map<DateTime, int?> totals;

  @override
  Widget build(BuildContext context) {
    final colors = Palette.of(context);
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
                    height: 48,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Container(
                        height: totals[date] == null || peak == 0
                            ? 3
                            : (48 * totals[date]! / peak).clamp(3.0, 48.0),
                        width: 15,
                        decoration: BoxDecoration(
                          color: totals[date] != null
                              ? colors.brand
                              : totals.containsKey(date)
                              ? colors.muted
                              : colors.line,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    weekdays[date.weekday - 1],
                    style: lettering(11, color: colors.muted),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
