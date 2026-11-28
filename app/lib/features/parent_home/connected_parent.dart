import 'package:material_ui/material_ui.dart';

import 'design.dart';
import 'parent_data.dart';

class ConnectedParent extends StatelessWidget {
  const ConnectedParent({
    super.key,
    required this.data,
    required this.analysis,
    required this.openAccount,
  });
  final ParentData data;
  final bool analysis;
  final VoidCallback openAccount;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) {
      final report = data.report;
      final interests = (report?['interests'] as List? ?? [])
          .cast<Map<String, dynamic>>();
      final actions = (report?['actions'] as List? ?? [])
          .cast<Map<String, dynamic>>();
      return ListView(
        primary: false,
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          110 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  analysis ? '분석' : '아이의 오늘',
                  style: lettering(28, weight: FontWeight.w800),
                ),
              ),
              if (data.connection.supportId != null)
                IconButton(
                  onPressed: data.loading ? null : () => data.refresh(),
                  icon: const Icon(Icons.refresh),
                  tooltip: '새로고침',
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (data.source == 'synthetic') const Text('합성 시연 데이터'),
          if (data.connection.supportId == null)
            OutlinedButton(
              onPressed: openAccount,
              child: const Text('내 정보에서 로그인'),
            )
          else if (data.loading)
            const Center(child: CircularProgressIndicator())
          else if (data.error != null) ...[
            Text(data.error.toString()),
            TextButton(
              onPressed: () => data.refresh(),
              child: const Text('다시 시도'),
            ),
          ] else if (data.childId == null)
            const Text('연결된 자녀가 없어요.')
          else ...[
            if (data.children.length > 1)
              DropdownButton<String>(
                value: data.childId,
                isExpanded: true,
                items: [
                  for (var i = 0; i < data.children.length; i++)
                    DropdownMenuItem(
                      value: data.children[i],
                      child: Text(
                        data.childNames[data.children[i]] ?? '자녀 ${i + 1}',
                      ),
                    ),
                ],
                onChanged: (id) {
                  if (id != null) data.refresh(selectedChild: id);
                },
              ),
            if (analysis) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => _GoalDialog(data: data),
                  ),
                  child: const Text('사용 목표'),
                ),
              ),
              if (data.usage.isEmpty) const Text('선택한 기간에 이용 기록이 없어요.'),
              for (final row in data.usage)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${row['appKey'] ?? row['category']}'),
                  subtitle: Text('${row['localDate']}'),
                  trailing: Text(
                    row['durationMs'] == null
                        ? '시간 정보 없음'
                        : '${(row['durationMs'] as num) ~/ 60000}분',
                  ),
                ),
            ] else if (report == null || report['status'] == 'empty')
              const Text('아직 이용 기록이 없어요.')
            else if (report['status'] == 'pending')
              const Text('이용 기록을 분석하고 있어요.')
            else if (report['status'] == 'error')
              const Text('리포트를 불러오지 못했어요. 다시 시도해 주세요.')
            else ...[
              if (report['stale'] == true)
                Text(
                  '이전 리포트 · ${report['refreshStatus'] == 'pending' ? '새 기록을 분석 중이에요.' : '갱신 상태를 확인해 주세요.'}',
                  style: lettering(14, color: Palette.muted),
                ),
              if (report['generatedAt'] != null)
                Text(
                  '생성 시각: ${report['generatedAt']}',
                  style: lettering(13, color: Palette.muted),
                ),
              const SizedBox(height: 12),
              Text('요즘 관심사', style: lettering(18, weight: FontWeight.w700)),
              if (interests.isEmpty) const Text('관심사를 보여 주기에는 기록이 부족해요.'),
              for (final interest in interests)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${interest['keyword']}'),
                  subtitle: Text('${interest['description'] ?? ''}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showModalBottomSheet<void>(
                    context: context,
                    showDragHandle: true,
                    builder: (context) => SafeArea(
                      child: ListView(
                        shrinkWrap: true,
                        padding: const EdgeInsets.all(24),
                        children: [
                          Text(
                            '${interest['keyword']}',
                            style: lettering(22, weight: FontWeight.w800),
                          ),
                          Text('${interest['description'] ?? ''}'),
                          for (final row in data.evidenceUsage.where(
                            (row) => (interest['evidenceIds'] as List? ?? [])
                                .contains(row['id']),
                          ))
                            Text(
                              '${row['localDate']} · ${row['appKey'] ?? row['category']} · ${row['durationMs'] == null ? '시간 정보 없음' : '${(row['durationMs'] as num) ~/ 60000}분'}',
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (actions.isNotEmpty) ...[
                Text('오늘 건넬 질문', style: lettering(18, weight: FontWeight.w700)),
                for (final action in actions) Text('${action['title'] ?? ''}'),
              ],
              if (report['situation'] is Map &&
                  (report['situation'] as Map)['message'] != null) ...[
                const SizedBox(height: 16),
                Text('${(report['situation'] as Map)['message']}'),
              ],
            ],
          ],
        ],
      );
    },
  );
}

class _GoalDialog extends StatefulWidget {
  const _GoalDialog({required this.data});
  final ParentData data;
  @override
  State<_GoalDialog> createState() => _GoalDialogState();
}

class _GoalDialogState extends State<_GoalDialog> {
  final minutes = TextEditingController();
  bool busy = true;
  String? message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await widget.data.loadGoals();
      final goals = widget.data.goals.where((goal) => goal['appKey'] == null);
      if (goals.isNotEmpty) {
        minutes.text = '${(goals.first['dailyLimitMs'] as num) ~/ 60000}';
      }
    } catch (e) {
      message = e.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _save() async {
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
      await widget.data.saveGoal(minutes: value);
      message = '목표를 저장했어요. 기기에서 자동으로 제한하지 않아요.';
    } catch (e) {
      message = e.toString();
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
          const Text('저장한 목표는 기기 사용 제한과 별개예요.'),
          TextField(
            controller: minutes,
            enabled: !busy,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: '하루 목표 (분)'),
          ),
          if (message != null) Text(message!),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('닫기'),
      ),
      FilledButton(onPressed: busy ? null : _save, child: const Text('목표 저장')),
    ],
  );
}
