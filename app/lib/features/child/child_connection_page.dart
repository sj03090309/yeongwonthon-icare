import 'package:material_ui/material_ui.dart';

import '../parent_home/community_connection.dart';

class ChildConnectionPage extends StatefulWidget {
  const ChildConnectionPage({
    super.key,
    required this.connection,
    this.disposeConnection = false,
  });
  final CommunityConnection connection;
  final bool disposeConnection;

  @override
  State<ChildConnectionPage> createState() => _ChildConnectionPageState();
}

class _ChildConnectionPageState extends State<ChildConnectionPage> {
  final accessCode = TextEditingController();
  final inviteCode = TextEditingController();
  final displayName = TextEditingController();
  bool busy = false;
  bool consent = false;
  bool joined = false;
  bool familyLoaded = false;
  bool restoring = true;
  String? error;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    try {
      await widget.connection.restore();
      if (widget.connection.supportId != null) await _loadFamily();
    } catch (e) {
      if (mounted) error = e.toString();
    } finally {
      if (mounted) setState(() => restoring = false);
    }
  }

  Future<void> _loadFamily() async {
    final me = await widget.connection.get('me');
    joined = me['family'] != null;
    consent = (me['scopes'] as List? ?? []).contains('usage');
    familyLoaded = true;
  }

  Future<void> _perform(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) error = e.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    accessCode.dispose();
    inviteCode.dispose();
    displayName.dispose();
    if (widget.disposeConnection) widget.connection.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('자녀 기기 연결')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        if (restoring)
          const Center(child: CircularProgressIndicator())
        else if (widget.connection.supportId == null) ...[
          const Text('자녀 테스트 계정으로 접속해 주세요.'),
          TextField(
            controller: accessCode,
            obscureText: true,
            decoration: const InputDecoration(labelText: '테스트 접속 코드'),
          ),
          FilledButton(
            onPressed: busy
                ? null
                : () => _perform(() async {
                    await widget.connection.signIn(accessCode.text.trim());
                    accessCode.clear();
                    await _loadFamily();
                  }),
            child: const Text('접속'),
          ),
        ] else if (!familyLoaded) ...[
          const Text('가족 연결 상태를 확인하지 못했어요.'),
          OutlinedButton(
            onPressed: busy ? null : () => _perform(_loadFamily),
            child: const Text('가족 상태 다시 확인'),
          ),
        ] else if (!joined) ...[
          const Text('부모가 발급한 가족 연결 코드를 입력해 주세요.'),
          TextField(
            controller: inviteCode,
            decoration: const InputDecoration(labelText: '가족 연결 코드'),
          ),
          TextField(
            controller: displayName,
            maxLength: 30,
            decoration: const InputDecoration(labelText: '가족에게 보여 줄 이름 (선택)'),
          ),
          CheckboxListTile(
            value: consent,
            onChanged: busy
                ? null
                : (value) => setState(() => consent = value ?? false),
            title: const Text('앱 이용 통계 수집에 동의해요'),
            subtitle: const Text('앱별 사용시간과 날짜를 수집하며 대화 내용이나 입력한 글은 수집하지 않아요.'),
          ),
          FilledButton(
            onPressed: busy || !consent
                ? null
                : () => _perform(() async {
                    await widget.connection.joinFamily(
                      inviteCode.text.trim(),
                      usageConsent: consent,
                      displayName: displayName.text.trim(),
                    );
                    joined = true;
                    inviteCode.clear();
                  }),
            child: const Text('가족 연결'),
          ),
        ] else ...[
          const Text('가족이 연결되었어요.'),
          const Text('자동 수집은 아직 지원하지 않아요.'),
          if (consent)
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () => _perform(() async {
                      await widget.connection.put('me/consent', {
                        'version': 'v1',
                        'scopes': ['usage'],
                        'enabled': false,
                      });
                      consent = false;
                    }),
              child: const Text('수집 동의 철회'),
            )
          else ...[
            const Text('수집 동의를 철회했어요.'),
            const Text('다시 동의하면 앱별 사용시간과 날짜를 수집할 수 있어요.'),
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () => _perform(() async {
                      await widget.connection.put('me/consent', {
                        'version': 'v1',
                        'scopes': ['usage'],
                        'enabled': true,
                      });
                      consent = true;
                    }),
              child: const Text('수집 동의 다시 설정'),
            ),
          ],
        ],
        if (error != null) Text(error!),
      ],
    ),
  );
}
