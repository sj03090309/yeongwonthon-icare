import 'package:material_ui/material_ui.dart';

import 'community_connection.dart';
import 'design.dart';
import 'home_designs.dart' show ConversationCard;

typedef _Json = Map<String, dynamic>;

String _date(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

typedef _Reading = ({
  List<String> children,
  Map<String, String> childNames,
  String? child,
  _Json? data,
  String? error,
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
    if (old.visible != widget.visible ||
        old.supportId != widget.supportId ||
        old.childId != widget.childId ||
        old.connection != widget.connection) {
      reload();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.visible) setState(reload);
  }

  void reload() {
    final account = widget.supportId;
    reading = widget.visible && account != null
        ? load(widget.connection, account, widget.childId, widget.analysis)
        : null;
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
      throw const FormatException('계정이 변경됐어요. 다시 로그인해 주세요.');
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
    String? error;
    if (child != null) {
      try {
        data = analysis
            ? await api.usage(child, from, to)
            : await api.latestReport(child);
        if (data['source'] != 'live') {
          data = null;
          error = '요청한 출처의 기록을 확인할 수 없어요.';
        }
      } catch (e) {
        error = e.toString();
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
                onPressed: () => setState(reload),
                icon: const Icon(Icons.refresh),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (widget.supportId == null) ...[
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
        ] else if (widget.visible)
          FutureBuilder<_Reading>(
            future: reading,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snap.hasError) {
                return Text(snap.error.toString(), style: lettering(15));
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
                  if (analysis)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton(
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
                  if (result.error != null)
                    Text(result.error!, style: lettering(15))
                  else if (analysis)
                    _Usage(result.data!, from: result.from, to: result.to)
                  else
                    _Report(result.data!, key: ValueKey(result.child)),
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
    } catch (error) {
      if (mounted) message = error.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    final value = int.tryParse(minutes.text);
    if (value == null || value < 0 || value > 1440) {
      setState(() => message = '0분부터 1440분까지 입력해 주세요.');
      return;
    }
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await widget.connection.put(path, {'dailyLimitMs': value * 60000});
      if (mounted) message = '목표를 저장했어요. 기기에서 자동으로 제한하지 않아요.';
    } catch (error) {
      if (mounted) message = error.toString();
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
          const Text('저장한 목표는 기기에서 자동으로 제한하지 않아요.'),
          TextField(
            controller: minutes,
            enabled: !busy && loaded,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: '하루 목표 (분)'),
          ),
          if (message != null) Text(message!),
          if (!loaded && !busy)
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
  const _Report(this.data, {super.key});
  final _Json data;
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
        Text('요즘 관심사', style: lettering(20, weight: FontWeight.w800)),
        if (generated != null)
          Text(
            '${data['stale'] == true ? '이전 리포트' : '리포트 갱신'} · ${_date(generated)} ${generated.hour.toString().padLeft(2, '0')}:${generated.minute.toString().padLeft(2, '0')}',
            style: lettering(13, color: Palette.muted),
          ),
        if (period != null)
          Text(
            '관측 기간  ${period['from']} ~ ${period['to']}',
            style: lettering(13, color: Palette.muted),
          ),
        const SizedBox(height: 12),
        if (status != 'ready') Text(statusText(status), style: lettering(16)),
        if (data['stale'] == true && refresh != null && refresh != status)
          Text(statusText(refresh), style: lettering(14, color: Palette.muted)),
        for (final interest in interests)
          Card(
            color: Palette.white,
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 8),
            child: ExpansionTile(
              key: PageStorageKey('${key}_${interest['keyword']}'),
              title: Text(
                interest['keyword'] as String,
                style: lettering(18, weight: FontWeight.w700),
              ),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              expandedAlignment: Alignment.centerLeft,
              children: [
                Text(interest['description'] as String, style: lettering(15)),
              ],
            ),
          ),
        if (questions.isNotEmpty) ...[
          const SizedBox(height: 12),
          ConversationCard(question: questions.first),
        ],
        if (situation != null && situation.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Text(situation, style: lettering(14, color: Palette.muted)),
          ),
      ],
    );
  }
}

class _Usage extends StatelessWidget {
  const _Usage(this.data, {required this.from, required this.to});
  final _Json data;
  final String from, to;
  String duration(int ms) {
    final seconds = ms ~/ 1000, minutes = seconds ~/ 60;
    if (ms > 0 && seconds == 0) return '1초 미만';
    if (minutes == 0) return '$seconds초';
    if (minutes < 60) {
      return seconds % 60 == 0 ? '$minutes분' : '$minutes분 ${seconds % 60}초';
    }
    return '${minutes ~/ 60}시간 ${minutes % 60}분';
  }

  @override
  Widget build(BuildContext context) {
    final byDay = <String, List<_Json>>{};
    for (final item in (data['usage'] as List).cast<_Json>()) {
      (byDay[item['localDate'] as String] ??= []).add(item);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('최근 7일 이용 기록', style: lettering(20, weight: FontWeight.w800)),
        Text('$from ~ $to', style: lettering(13, color: Palette.muted)),
        const SizedBox(height: 12),
        if (byDay.isEmpty) Text('이 기간에 수신한 이용 기록이 없어요.', style: lettering(16)),
        for (final day in (byDay.keys.toList()..sort((a, b) => b.compareTo(a))))
          Card(
            color: Palette.white,
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    day,
                    style: lettering(
                      14,
                      color: Palette.muted,
                      weight: FontWeight.w700,
                    ),
                  ),
                  for (final item in byDay[day]!)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              (item['appKey'] as String?)?.isNotEmpty == true
                                  ? item['appKey'] as String
                                  : item['category'] as String,
                              style: lettering(16),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            item['durationMs'] == null
                                ? '시간 미확인'
                                : duration(item['durationMs'] as int),
                            style: lettering(16, weight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
