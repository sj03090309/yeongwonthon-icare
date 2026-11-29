import 'package:material_ui/material_ui.dart';

import 'community_connection.dart';

class AppPolicyPage extends StatefulWidget {
  const AppPolicyPage({
    super.key,
    required this.connection,
    required this.childId,
    required this.usage,
  });

  final CommunityConnection connection;
  final String childId;
  final List usage;

  @override
  State<AppPolicyPage> createState() => _AppPolicyPageState();
}

class _AppPolicyPageState extends State<AppPolicyPage> {
  late Future<Map<String, dynamic>> _policies = widget.connection.get(_path);
  bool _saving = false;

  String get _path =>
      'children/${Uri.encodeComponent(widget.childId)}/app-policies';

  Future<void> _save(String key, String mode) async {
    int? minutes;
    if (mode == 'limit') {
      final controller = TextEditingController(text: '30');
      minutes = await showDialog<int>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('하루 이용 시간'),
          content: TextField(
            controller: controller,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: '분 (1~1440)'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('취소'),
            ),
            TextButton(
              onPressed: () {
                final value = int.tryParse(controller.text);
                if (value != null && value >= 1 && value <= 1440) {
                  Navigator.pop(context, value);
                }
              },
              child: const Text('확인'),
            ),
          ],
        ),
      );
      controller.dispose();
      if (minutes == null || !mounted) return;
    }
    setState(() => _saving = true);
    try {
      await widget.connection.put(_path, {
        'appKey': key,
        'mode': mode,
        if (minutes != null) 'dailyLimitMs': minutes * 60000,
      });
      if (!mounted) return;
      setState(() => _policies = widget.connection.get(_path));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('설정을 저장했어요. 자녀 기기 반영 여부는 아직 확인되지 않았어요.')),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('설정을 저장하지 못했어요. 다시 시도해 주세요.')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final apps = <String, String>{};
    for (final entry in widget.usage) {
      if (entry is Map &&
          entry['appKey'] is String &&
          entry['appName'] is String) {
        final key = entry['appKey'] as String;
        final name = (entry['appName'] as String).trim();
        if (RegExp(r'^[a-f0-9]{64}$').hasMatch(key) && name.isNotEmpty) {
          apps[key] = name;
        }
      }
    }
    return Scaffold(
      appBar: AppBar(title: const Text('앱 사용 관리')),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _policies,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(child: Text('앱 설정을 불러오지 못했어요.'));
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final policies = <String, Map>{};
          for (final entry in snapshot.data!['policies'] as List? ?? const []) {
            if (entry is Map && entry['appKey'] is String) {
              policies[entry['appKey'] as String] = entry;
            }
          }
          if (apps.isEmpty) {
            return const Center(child: Text('최근 이용 기록에서 확인된 앱이 없어요.'));
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                '설정은 서버에 저장되며, 자녀 기기에서 동기화하고 관리 권한이 있어야 적용됩니다. 시간 제한은 아직 기기에 적용되지 않습니다.',
              ),
              for (final app in apps.entries)
                ListTile(
                  title: Text(app.value),
                  subtitle: Text(switch (policies[app.key]?['mode']) {
                    'block' => '차단 설정',
                    'limit' =>
                      '하루 ${(policies[app.key]?['dailyLimitMs'] as int? ?? 0) ~/ 60000}분 설정',
                    _ => '허용 설정',
                  }),
                  trailing: PopupMenuButton<String>(
                    enabled: !_saving,
                    onSelected: (mode) => _save(app.key, mode),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'allow', child: Text('허용')),
                      PopupMenuItem(value: 'block', child: Text('차단')),
                      PopupMenuItem(value: 'limit', child: Text('시간 제한')),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
