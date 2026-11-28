import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../../platform/child_collection_control.dart';
import '../../platform/collection_bridge.dart';
import '../../platform/device_bridge.dart';
import '../billing/billing_data.dart';
import '../billing/billing_page.dart';
import 'community_post_page.dart';
import 'design.dart';
import 'session_store.dart';

typedef _Json = Map<String, dynamic>;

class CommunityConnection extends ChangeNotifier {
  CommunityConnection(
    String baseUrl, {
    http.Client? client,
    this.sessionStore,
    this.role = 'parent',
    ChildCollectionControl? collectionControl,
  }) : assert(role == 'parent' || role == 'child'),
       base = Uri.base.resolve(baseUrl),
       collectionControl =
           collectionControl ??
           (role == 'child' &&
                   sessionStore is SecureSessionStore &&
                   !kIsWeb &&
                   defaultTargetPlatform == TargetPlatform.android
               ? ChildCollectionControl(
                   (child, scope) =>
                       CollectionBridge(baseUrl, child, scope: scope),
                 )
               : null),
       _client = client ?? http.Client() {
    if (role == 'parent') {
      _billing = BillingData(_billingRequest, _testDeviceKey);
    }
  }

  final Uri base;
  final http.Client _client;
  final SessionStore? sessionStore;
  final String role;
  final ChildCollectionControl? collectionControl;
  String _deviceKey = _testDeviceKey();
  String? _token, supportId;
  bool _closed = false;
  Future<void>? _restoration;
  BillingData? _billing;

  BillingData? get billing => _billing;

  Future<Map<String, dynamic>> get(String path) async {
    final generation = collectionControl?.generation;
    final result = await _request(path);
    if (path == 'me') await _syncCollection(result, generation: generation);
    return result;
  }

  Future<Map<String, dynamic>> put(
    String path,
    Map<String, dynamic> body,
  ) async {
    final control = collectionControl,
        child = supportId,
        token = _token,
        scope = activityScope;
    if (path == 'me/consent' &&
        control != null &&
        child != null &&
        token != null &&
        scope != null) {
      if (body['enabled'] == false) {
        await control.withdraw(child, scope, token);
        return {'activeScopes': <String>[]};
      }
      if (body['enabled'] == true) {
        await control.beforeConsentEnable(child, scope, token);
      }
    }
    final result = await _request(path, body: body, method: 'PUT');
    if (path == 'me/consent' && body['enabled'] == true && control != null) {
      await get('me');
    }
    return result;
  }

  String newConsentIntentKey() => _testDeviceKey();

  Future<Map<String, dynamic>> setUsageConsent(
    bool enabled, {
    String? idempotencyKey,
  }) async {
    final control = collectionControl,
        child = supportId,
        token = _token,
        scope = activityScope;
    if (!enabled &&
        control != null &&
        child != null &&
        token != null &&
        scope != null) {
      await control.withdraw(child, scope, token);
      return {'activeScopes': <String>[]};
    }
    if (enabled &&
        control != null &&
        child != null &&
        token != null &&
        scope != null) {
      await control.beforeConsentEnable(child, scope, token);
    }
    final result = await _request(
      'me/consent',
      body: {
        'version': 'v1',
        'scopes': ['usage'],
        'enabled': enabled,
      },
      method: 'PUT',
      idempotencyKey: idempotencyKey,
    );
    if (enabled && control != null) await get('me');
    return result;
  }

  String? get activityScope {
    final account = supportId;
    if (_closed || role != 'child' || account == null || _token == null) {
      return null;
    }
    return CollectionBridge.scopeFor(base.toString(), account, _deviceKey);
  }

  Future<String> withdrawActivityConsent(
    DeviceBridge bridge, {
    required bool begin,
  }) async {
    final account = supportId;
    final token = _token;
    final scope = activityScope;
    if (account == null || token == null || scope == null) {
      throw const _CommunityError('세션이 변경되었어요. 다시 로그인하세요.');
    }
    if (begin && collectionControl != null) {
      return collectionControl!.withdraw(account, scope, token);
    }
    final result = await bridge.withdrawActivityConsent(
      scope: scope,
      origin: base.origin,
      token: token,
      childId: account,
      begin: begin,
    );
    if (begin) {
      await collectionControl?.sync(account, scope, {
        'role': 'child',
        'id': account,
        'family': null,
        'scopes': <String>[],
      });
    }
    return result;
  }

  Future<int> sendActivity(
    DeviceBridge bridge, {
    required String scope,
    required String epoch,
    Map<String, dynamic>? batch,
  }) {
    final token = _token;
    if (token == null || scope != activityScope) {
      throw const _CommunityError('세션이 변경되었어요. 다시 로그인하세요.');
    }
    return bridge.uploadActivity(
      scope: scope,
      epoch: epoch,
      origin: base.origin,
      token: token,
      batch: batch,
    );
  }

  Future<Map<String, dynamic>> joinFamily(
    String code, {
    required bool usageConsent,
    String displayName = '',
  }) async {
    final result = await _request(
      'families/join',
      body: {
        'code': code,
        'consentVersion': 'v1',
        'scopes': usageConsent ? ['usage'] : <String>[],
        if (displayName.isNotEmpty) 'displayName': displayName,
      },
    );
    if (collectionControl != null) await get('me');
    return result;
  }

  Future<void> _syncCollection(
    Map<String, dynamic> profile, {
    int? generation,
  }) async {
    final child = supportId, scope = activityScope;
    if (role == 'child' && child != null && scope != null) {
      await collectionControl?.sync(
        child,
        scope,
        profile,
        generation: generation,
      );
    }
  }

  Future<void> restore() => _restoration ??= _restore();
  Future<void> _restore() async {
    try {
      final stored = await sessionStore?.read();
      if (stored == null || _closed) return;
      final saved = jsonDecode(stored) as Map<String, dynamic>;
      final device = saved['device'];
      if (device is String && RegExp(r'^[0-9a-f]{64}$').hasMatch(device)) {
        _deviceKey = device;
      }
      final token = saved['token'];
      if (token is! String || token.isEmpty) return;
      _token = token;
      final generation = collectionControl?.generation;
      final me = await _request('me');
      if (_closed) return;
      if (me['role'] != role || me['id'] is! String) {
        _token = null;
        return;
      }
      final id = me['id'] as String;
      if (saved['id'] != id) {
        await sessionStore?.write(
          jsonEncode({'token': token, 'device': _deviceKey, 'id': id}),
        );
      }
      if (_closed) return;
      supportId = id;
      _billing?.setSession(id, subscription: me['subscription']);
      notifyListeners();
      try {
        await _syncCollection(me, generation: generation);
      } catch (_) {
        /* Session remains valid if scheduling fails. */
      }
    } catch (_) {
      _token = null;
    }
  }

  static String _testDeviceKey() {
    final random = Random.secure();
    return List.generate(
      32,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  Future<_Json> _request(
    String path, {
    _Json? body,
    Map<String, String>? query,
    String method = 'POST',
    String? idempotencyKey,
  }) async {
    final uri = base.resolve('/v1/$path').replace(queryParameters: query);
    final session = _token;
    final headers = {
      if (session != null) 'authorization': 'Bearer $session',
      if (body != null) 'content-type': 'application/json',
      'idempotency-key': ?idempotencyKey,
    };
    late http.Response reply;
    try {
      reply =
          await (body == null
                  ? _client.get(uri, headers: headers)
                  : method == 'PUT'
                  ? _client.put(uri, headers: headers, body: jsonEncode(body))
                  : _client.post(uri, headers: headers, body: jsonEncode(body)))
              .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const _CommunityError('서버 응답이 늦어지고 있어요. 다시 시도해 주세요.');
    } on http.ClientException {
      throw const _CommunityError('서버에 연결할 수 없어요. 연결 상태를 확인해 주세요.');
    }
    if (reply.statusCode == 401 && path != 'sessions/demo') {
      if (!_closed && session == _token) {
        _token = null;
        supportId = null;
        _billing?.setSession(null);
        if (sessionStore != null) {
          try {
            await sessionStore!.write(jsonEncode({'device': _deviceKey}));
          } catch (_) {}
        }
        notifyListeners();
      }
      throw const _CommunityError('세션이 만료되었어요. 내 정보에서 다시 로그인하세요.', 401);
    }
    if (reply.statusCode != 200) {
      if (reply.statusCode == 403 && _consentRequired(reply)) {
        throw const _CommunityError('자녀가 사용 기록 공유에 동의해야 볼 수 있어요.');
      }
      throw _CommunityError(switch (reply.statusCode) {
        401 => '테스트 접속 코드를 확인해 주세요.',
        403 => '이 계정으로 현재 이용할 수 없어요.',
        404 => '요청한 내용을 찾을 수 없어요.',
        429 => '잠시 후 다시 시도해 주세요.',
        _ => '요청을 처리하지 못했어요. 다시 시도해 주세요.',
      }, reply.statusCode);
    }
    return jsonDecode(utf8.decode(reply.bodyBytes)) as _Json;
  }

  bool _consentRequired(http.Response response) {
    try {
      return switch (jsonDecode(utf8.decode(response.bodyBytes))) {
        {'error': {'code': 'CONSENT_REQUIRED'}} => true,
        _ => false,
      };
    } on FormatException {
      return false;
    }
  }

  Future<_Json> _billingRequest(
    String path, {
    _Json? body,
    String? requestKey,
  }) async {
    if (_closed || role != 'parent' || _token == null || supportId == null) {
      throw const BillingRequestFailure('부모 계정으로 로그인해 주세요.', 401);
    }
    try {
      return await _request(path, body: body, idempotencyKey: requestKey);
    } on _CommunityError catch (error) {
      final message = switch ((error.statusCode, body != null)) {
        (403, true) => '이 환경에서는 가상 구독을 변경할 수 없어요.',
        (409, true) => '변경 요청이 충돌했어요. 현재 이용권을 다시 조회해 주세요.',
        _ => error.message,
      };
      throw BillingRequestFailure(message, error.statusCode);
    }
  }

  Future<Map<String, dynamic>> profile() async {
    final billing = _billing;
    final version = billing?.sessionVersion;
    final result = await get('me');
    if (!_closed &&
        billing != null &&
        version != null &&
        result['id'] == supportId) {
      billing.seedSubscription(version, result['subscription']);
    }
    return result;
  }

  Future<Map<String, dynamic>> latestReport(String child) => _request(
    'children/${Uri.encodeComponent(child)}/reports/latest',
    query: const {'source': 'live'},
  );

  Future<Map<String, dynamic>> usage(String child, String from, String to) =>
      _request(
        'children/${Uri.encodeComponent(child)}/usage',
        query: {'from': from, 'to': to, 'source': 'live'},
      );

  Future<Map<String, dynamic>> invite() async {
    final me = await profile();
    final family = me['family'] as _Json?;
    final id =
        family?['id'] ?? (await _request('families', body: {}))['familyId'];
    return _request(
      'families/${Uri.encodeComponent(id as String)}/invites',
      body: {},
    );
  }

  Future<void> signIn(String code) async {
    await _restoration;
    if (_closed) return;
    final result = await _request(
      'sessions/demo',
      body: {
        'role': role,
        'demo_access_code': code,
        'device_credential': _deviceKey,
      },
    );
    if (_closed) return;
    final token = result['token'] as String;
    final id = result['user']['id'] as String;
    await sessionStore?.write(
      jsonEncode({'token': token, 'device': _deviceKey, 'id': id}),
    );
    if (_closed) return;
    _token = token;
    supportId = id;
    _billing?.setSession(id, subscription: result['subscription']);
    notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _billing?.dispose();
    _client.close();
    super.dispose();
  }
}

class _CommunityError implements Exception {
  const _CommunityError(this.message, [this.statusCode]);
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class ParentAccount extends StatefulWidget {
  const ParentAccount({super.key, required this.connection, this.openChild});
  final CommunityConnection connection;
  final VoidCallback? openChild;
  @override
  State<ParentAccount> createState() => _ParentAccountState();
}

class _ParentAccountState extends State<ParentAccount> {
  final code = TextEditingController();
  String? error;
  bool busy = false;
  @override
  void dispose() {
    code.dispose();
    super.dispose();
  }

  Future<void> inviteChild() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.connection.invite();
      if (!mounted || widget.connection.supportId == null) return;
      final expiry = DateTime.parse(result['expiresAt'] as String).toLocal();
      final time =
          '${expiry.hour.toString().padLeft(2, '0')}:${expiry.minute.toString().padLeft(2, '0')}';
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('자녀 연결 코드'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('자녀 기기에서 이 코드를 입력하세요. $time까지 사용할 수 있어요.'),
              const SizedBox(height: 12),
              SelectableText(result['code'] as String),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Clipboard.setData(
                ClipboardData(text: result['code'] as String),
              ),
              child: const Text('코드 복사'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('닫기'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> connect() async {
    if (busy || code.text.trim().isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (widget.connection.supportId == null) {
        await widget.connection.signIn(code.text.trim());
        code.clear();
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.connection.supportId;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 95),
      children: [
        Text('내 정보', style: lettering(28, weight: FontWeight.w800)),
        const SizedBox(height: 18),
        if (widget.openChild != null)
          OutlinedButton(
            onPressed: widget.openChild,
            child: const Text('자녀 기기 연결'),
          ),
        if (id == null) ...[
          Text('부모 테스트 계정 연결', style: lettering(19, weight: FontWeight.w700)),
          const SizedBox(height: 10),
          TextField(
            controller: code,
            obscureText: true,
            onSubmitted: (_) => connect(),
            decoration: const InputDecoration(labelText: '테스트 접속 코드'),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(error!),
            ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: busy ? null : connect,
            child: Text(busy ? '연결 중…' : '로그인'),
          ),
        ] else ...[
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: busy ? null : inviteChild,
              icon: const Icon(Icons.link),
              label: const Text('자녀 연결 코드 발급'),
            ),
          ),
          if (error != null) Text(error!),
          if (widget.connection.billing case final billing?) ...[
            const SizedBox(height: 16),
            BillingAccountCard(
              key: ValueKey(billing.sessionVersion),
              data: billing,
            ),
          ],
          const SizedBox(height: 20),
          Text('지원용 계정 ID', style: lettering(19, weight: FontWeight.w700)),
          const SizedBox(height: 8),
          SelectableText(id),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.copy_outlined),
              label: const Text('ID 복사'),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: id));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('지원용 ID를 복사했어요.')),
                  );
                }
              },
            ),
          ),
        ],
      ],
    );
  }
}

class ConnectedCommunity extends StatefulWidget {
  const ConnectedCommunity({
    super.key,
    required this.connection,
    required this.supportId,
    required this.visible,
    required this.openAccount,
  });
  final CommunityConnection connection;
  final String? supportId;
  final bool visible;
  final VoidCallback openAccount;
  @override
  State<ConnectedCommunity> createState() => _ConnectedCommunityState();
}

class _ConnectedCommunityState extends State<ConnectedCommunity> {
  Future<_Json>? posts;
  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void didUpdateWidget(ConnectedCommunity old) {
    super.didUpdateWidget(old);
    if (old.connection != widget.connection ||
        old.supportId != widget.supportId ||
        (!old.visible && widget.visible)) {
      reload();
    }
  }

  void reload() {
    posts = widget.supportId != null && widget.visible
        ? widget.connection._request('posts', query: const {'source': 'live'})
        : null;
  }

  Future<void> open(_Json post) async {
    final connection = widget.connection;
    final account = widget.supportId;
    if (account == null || connection.supportId != account) return;
    final id = Uri.encodeComponent(post['id'] as String);
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _PostPage(
          connection: connection,
          supportId: account,
          path: 'posts/$id',
        ),
      ),
    );
    if (mounted &&
        widget.connection == connection &&
        widget.supportId == account &&
        connection.supportId == account) {
      setState(reload);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    primary: false,
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 95),
    children: [
      Row(
        children: [
          Expanded(
            child: Text('커뮤니티', style: lettering(28, weight: FontWeight.w800)),
          ),
          if (widget.supportId != null)
            IconButton(
              tooltip: '새로고침',
              icon: const Icon(Icons.refresh),
              onPressed: () => setState(reload),
            ),
        ],
      ),
      const SizedBox(height: 12),
      if (widget.supportId == null)
        OutlinedButton(
          onPressed: widget.openAccount,
          child: const Text('내 정보에서 로그인'),
        )
      else
        FutureBuilder<_Json>(
          key: ValueKey((widget.connection, widget.supportId)),
          future: posts,
          builder: (context, result) {
            // During refresh, FutureBuilder keeps the previous data for this
            // account. Keep the same rows visible so returning preserves scroll.
            final data = result.data;
            if (data == null) {
              if (result.connectionState == ConnectionState.done &&
                  result.hasError) {
                return Text(result.error.toString());
              }
              if (posts == null) return const SizedBox.shrink();
              return const Center(child: CircularProgressIndicator());
            }
            final list = (data['posts'] as List).cast<_Json>();
            if (list.isEmpty) return const Text('표시할 게시글이 없어요.');
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var index = 0; index < list.length; index++) ...[
                  if (index > 0) const Divider(height: 1, color: Palette.line),
                  CommunityListRow(
                    title: list[index]['title'] as String,
                    byline: list[index]['authorAlias'] as String,
                    authorBadge: BillingPlanId.parsePaidBadge(
                      list[index]['authorBadge'],
                    ),
                    onTap: () => open(list[index]),
                  ),
                ],
              ],
            );
          },
        ),
    ],
  );
}

class _PostPage extends StatefulWidget {
  const _PostPage({
    required this.connection,
    required this.supportId,
    required this.path,
  });
  final CommunityConnection connection;
  final String supportId, path;
  @override
  State<_PostPage> createState() => _PostPageState();
}

class _PostPageState extends State<_PostPage> {
  static const _sessionChanged = '세션이 변경되었어요. 다시 로그인하세요.';
  late Future<_Json> post = read();

  bool get _activeAccount => widget.connection.supportId == widget.supportId;

  Future<_Json> read() =>
      widget.connection._request(widget.path, query: const {'source': 'live'});

  Future<void> report(String path) async {
    if (!_activeAccount) return;
    final receipt = await showDialog<String>(
      context: context,
      builder: (_) => _ReportForm(
        connection: widget.connection,
        supportId: widget.supportId,
        path: path,
      ),
    );
    if (receipt != null && mounted && _activeAccount) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('신고를 접수했어요. 접수 번호 $receipt')));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.connection,
    builder: (context, _) {
      if (!_activeAccount) {
        return const CommunityPostPage(
          content: Center(child: Text(_sessionChanged)),
        );
      }
      return FutureBuilder<_Json>(
        future: post,
        builder: (context, result) {
          final item = result.data;
          return CommunityPostPage(
            onRefresh: () {
              final next = read();
              setState(() {
                post = next;
              });
            },
            onReport: item == null
                ? null
                : () => report('${widget.path}/reports'),
            content: item == null ? _placeholder(result) : _article(item),
          );
        },
      );
    },
  );

  Widget _placeholder(AsyncSnapshot<_Json> result) =>
      result.connectionState == ConnectionState.done && result.hasError
      ? Center(child: Text(result.error.toString()))
      : const Center(child: CircularProgressIndicator());

  Widget _article(_Json item) {
    final comments = (item['commentItems'] as List? ?? []).cast<_Json>();
    return CommunityPostArticle(
      title: item['title'] as String,
      byline: item['authorAlias'] as String,
      authorBadge: BillingPlanId.parsePaidBadge(item['authorBadge']),
      body: item['body'] as String,
      footer: [
        if (comments.isNotEmpty) ...[
          const SizedBox(height: 24),
          const Divider(height: 1, color: Palette.line),
          const SizedBox(height: 14),
          Semantics(
            header: true,
            child: Text('댓글', style: lettering(17, weight: FontWeight.w700)),
          ),
        ],
        for (final comment in comments)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    child: KoreanText(
                      comment['body'] as String,
                      style: lettering(
                        16,
                        weight: FontWeight.w400,
                        height: 1.62,
                      ),
                    ),
                  ),
                ),
                PopupMenuButton<VoidCallback>(
                  tooltip: '댓글 더보기',
                  icon: const Icon(Icons.more_horiz, color: Palette.muted),
                  onSelected: (action) => action(),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: () => report(
                        '${widget.path}/comments/${Uri.encodeComponent(comment['id'])}/reports',
                      ),
                      child: const Text('댓글 신고'),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _ReportForm extends StatefulWidget {
  const _ReportForm({
    required this.connection,
    required this.supportId,
    required this.path,
  });
  final CommunityConnection connection;
  final String supportId, path;
  @override
  State<_ReportForm> createState() => _ReportFormState();
}

class _ReportFormState extends State<_ReportForm> {
  final reason = TextEditingController();
  String category = 'other';
  bool busy = false;
  String? error;
  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy || reason.text.trim().isEmpty) return;
    if (widget.connection.supportId != widget.supportId) {
      setState(() => error = _PostPageState._sessionChanged);
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final r = await widget.connection._request(
        widget.path,
        body: {'category': category, 'reason': reason.text.trim()},
      );
      if (mounted) Navigator.of(context).pop(r['moderationId']);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('커뮤니티 신고'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: category,
            decoration: const InputDecoration(labelText: '신고 유형'),
            items: [
              for (final e in const {
                'spam': '광고·도배',
                'abuse': '욕설·비방',
                'privacy': '개인정보 노출',
                'other': '기타',
              }.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: busy ? null : (v) => setState(() => category = v!),
          ),
          TextField(
            controller: reason,
            maxLength: 500,
            minLines: 2,
            maxLines: 4,
            enabled: !busy,
            decoration: const InputDecoration(labelText: '신고 사유'),
            onChanged: (_) => setState(() {}),
          ),
          if (error != null) Text(error!),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('취소'),
      ),
      FilledButton(
        onPressed: busy || reason.text.trim().isEmpty ? null : submit,
        child: const Text('신고 접수'),
      ),
    ],
  );
}
