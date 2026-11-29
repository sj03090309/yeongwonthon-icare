import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../../platform/child_collection_control.dart';
import '../../platform/app_policy_bridge.dart';
import '../../platform/collection_bridge.dart';
import '../../platform/device_bridge.dart';
import '../billing/billing_data.dart';
import '../billing/billing_page.dart';
import '../child/family_link_qr.dart';
import 'account_settings_page.dart';
import 'community_post_page.dart';
import 'design.dart';
import 'recovery_notice.dart';
import 'request_failure.dart';
import 'session_store.dart';

typedef _Json = Map<String, dynamic>;

class CommunityConnection extends ChangeNotifier {
  CommunityConnection(
    String baseUrl, {
    http.Client? client,
    this.sessionStore,
    this.role = 'parent',
    this.childEnrollmentEnabled = false,
    ChildCollectionControl? collectionControl,
  }) : assert(role == 'parent' || role == 'child'),
       assert(!childEnrollmentEnabled || role == 'child'),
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
                   clearAppPolicies: () async {
                     await AppPolicyBridge().clear();
                   },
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
  final bool childEnrollmentEnabled;
  final ChildCollectionControl? collectionControl;
  String _deviceKey = _testDeviceKey();
  String? _token, supportId;
  bool _closed = false;
  Future<void>? _restoration;
  Future<void>? _signIn;
  bool _retryingRestore = false;
  IcareRequestFailure? _restoreFailure;
  BillingData? _billing;

  BillingData? get billing => _billing;
  IcareRequestFailure? get restoreFailure => _restoreFailure;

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
      throw const IcareRequestFailure('세션이 변경되었어요. 다시 로그인하세요.');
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
      throw const IcareRequestFailure('세션이 변경되었어요. 다시 로그인하세요.');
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

  Future<void> enrollChild(
    String code, {
    required bool usageConsent,
    String displayName = '',
  }) {
    if (!childEnrollmentEnabled) {
      return Future.error(const IcareRequestFailure('이 기기의 연결을 시작할 수 없어요.'));
    }
    return _signIn ??= _enrollChild(
      code,
      usageConsent,
      displayName,
    ).whenComplete(() => _signIn = null);
  }

  Future<void> _enrollChild(
    String code,
    bool usageConsent,
    String displayName,
  ) async {
    await _restoration;
    if (_closed) return;
    final store = sessionStore;
    if (store == null) {
      throw const IcareRequestFailure('기기에 연결 정보를 저장할 수 없어요.');
    }
    // Persist the device key first so recovery works if the server joins
    // the family and the response is lost before we can save the session.
    await store.write(jsonEncode({'device': _deviceKey}));
    if (_closed) return;
    await _acceptChildSession(
      await _request(
        'sessions/child',
        body: {
          'device_credential': _deviceKey,
          'code': code,
          'consentVersion': 'v1',
          'scopes': usageConsent ? ['usage'] : <String>[],
          if (displayName.isNotEmpty) 'displayName': displayName,
        },
      ),
    );
  }

  Future<void> _restoreChildSession() async {
    try {
      await _acceptChildSession(
        await _request(
          'sessions/child',
          body: {'device_credential': _deviceKey},
        ),
      );
    } on IcareRequestFailure catch (error) {
      if (error.statusCode != 404) rethrow;
    }
  }

  Future<void> _acceptChildSession(_Json result) {
    if (result
        case {
          'token': final String token,
          'user': {'id': final String id, 'role': 'child'},
        }
        when token.isNotEmpty && id.isNotEmpty) {
      return _commitSession(result);
    }
    throw IcareRequestFailure.unexpected;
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

  Future<void> retryRestore() {
    if (_signIn case final signingIn?) {
      return signingIn.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    }
    if (_restoreFailure == null || _retryingRestore) return restore();
    _retryingRestore = true;
    return _restoration = _restore().whenComplete(() {
      _retryingRestore = false;
    });
  }

  Future<void> _restore() async {
    IcareRequestFailure? failure;
    try {
      final stored = await sessionStore?.read();
      if (stored == null || _closed) return;
      final saved = jsonDecode(stored) as Map<String, dynamic>;
      final device = saved['device'];
      final savedDevice =
          device is String && RegExp(r'^[0-9a-f]{64}$').hasMatch(device);
      if (savedDevice) {
        _deviceKey = device;
      }
      final token = saved['token'];
      final restoreChild = childEnrollmentEnabled && savedDevice;
      if (token is! String || token.isEmpty) {
        if (restoreChild) await _restoreChildSession();
        return;
      }
      _token = token;
      final generation = collectionControl?.generation;
      final _Json me;
      try {
        me = await _request('me');
      } on IcareRequestFailure catch (error) {
        if (!restoreChild || error.statusCode != 401) rethrow;
        if (!_closed) await _restoreChildSession();
        return;
      }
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
      _restoreFailure = null;
      _billing?.setSession(id, subscription: me['subscription']);
      notifyListeners();
      try {
        await _syncCollection(me, generation: generation);
      } catch (_) {
        /* Session remains valid if scheduling fails. */
      }
    } catch (error) {
      _token = null;
      final requestFailure = IcareRequestFailure.from(error);
      if (androidRecoveryEnabled && requestFailure.statusCode != 401) {
        failure = requestFailure;
      }
    } finally {
      if (!_closed && failure != _restoreFailure) {
        _restoreFailure = failure;
        notifyListeners();
      }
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
    String? upstreamToken,
  }) async {
    final uri = base.resolve('/v1/$path').replace(queryParameters: query);
    final session = _token;
    final headers = {
      if ((upstreamToken ?? session) case final bearer?)
        'authorization': 'Bearer $bearer',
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
      throw androidRecoveryEnabled
          ? IcareRequestFailure.timeout
          : const IcareRequestFailure('서버 응답이 늦어지고 있어요. 다시 시도해 주세요.');
    } on http.ClientException {
      throw androidRecoveryEnabled
          ? IcareRequestFailure.connection
          : const IcareRequestFailure('서버에 연결할 수 없어요. 연결 상태를 확인해 주세요.');
    }
    if (reply.statusCode == 401 &&
        upstreamToken == null &&
        path != 'sessions/demo' &&
        path != 'sessions/child') {
      if (!_closed && session == _token) {
        _token = null;
        supportId = null;
        _billing?.setSession(null);
        if (childEnrollmentEnabled) {
          _restoreFailure = const IcareRequestFailure('기기 연결을 다시 확인해 주세요.');
        }
        if (sessionStore != null) {
          try {
            await sessionStore!.write(jsonEncode({'device': _deviceKey}));
          } catch (_) {}
        }
        notifyListeners();
      }
      throw IcareRequestFailure(
        childEnrollmentEnabled
            ? '세션이 만료되었어요. 기기 연결을 다시 확인해 주세요.'
            : '세션이 만료되었어요. 내 정보에서 다시 로그인하세요.',
        statusCode: 401,
      );
    }
    if (reply.statusCode != 200 && reply.statusCode != 201) {
      if (reply.statusCode == 403 && _consentRequired(reply)) {
        throw IcareRequestFailure(
          '자녀가 사용 기록 공유에 동의해야 볼 수 있어요.',
          statusCode: androidRecoveryEnabled ? 403 : null,
        );
      }
      final message = switch (reply.statusCode) {
        400 || 422 when path == 'sessions/child' || path == 'families/join' =>
          '가족 연결 코드와 입력 내용을 확인해 주세요.',
        400 || 422 when body != null && path == 'posts' => '제목과 내용을 확인해 주세요.',
        400 || 422 when body != null && path.endsWith('/comments') =>
          '댓글 내용을 확인해 주세요.',
        401 when upstreamToken != null => '로그인 상태를 확인할 수 없어요. 다시 로그인해 주세요.',
        401 => '테스트 접속 코드를 확인해 주세요.',
        403 => '이 계정으로 현재 이용할 수 없어요.',
        404 => '요청한 내용을 찾을 수 없어요.',
        409 when path == 'sessions/child' || path == 'families/join' =>
          '가족 연결 코드가 만료됐거나 이미 사용되었어요. 새 코드를 받아 주세요.',
        409
            when body != null &&
                (path == 'posts' || path.endsWith('/comments')) =>
          '등록 요청이 충돌했어요. 내용을 확인해 주세요.',
        429 => '잠시 후 다시 시도해 주세요.',
        _ => null,
      };
      throw IcareRequestFailure(
        message ??
            (androidRecoveryEnabled
                ? IcareRequestFailure.unexpected.message
                : '요청을 처리하지 못했어요. 다시 시도해 주세요.'),
        kind: message == null
            ? RecoveryKind.unexpected
            : RecoveryKind.informational,
        statusCode: reply.statusCode,
      );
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
    } on IcareRequestFailure catch (error) {
      final message = switch ((error.statusCode, body != null)) {
        (403, true) => '이 환경에서는 가상 구독을 변경할 수 없어요.',
        (409, true) => '변경 요청이 충돌했어요. 현재 이용권을 다시 조회해 주세요.',
        _ => error.message,
      };
      throw BillingRequestFailure(message, error.statusCode, kind: error.kind);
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

  Future<Map<String, dynamic>> extendedReport(
    String child,
    String period,
    String end,
  ) => _request(
    'children/${Uri.encodeComponent(child)}/reports/extended',
    query: {'source': 'live', 'period': period, 'end': end},
  );

  Future<Map<String, dynamic>> multiChildReport(String period, String end) =>
      _request(
        'reports/multi-child',
        query: {'source': 'live', 'period': period, 'end': end},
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

  Future<void> signIn(String code) {
    if (!androidRecoveryEnabled) return _connect(code);
    return _signIn ??= _connect(code).whenComplete(() {
      _signIn = null;
    });
  }

  Future<void> signInSupabase(String accessToken) {
    if (role != 'parent') {
      return Future.error(const IcareRequestFailure('부모 계정으로 로그인해 주세요.'));
    }
    return _signIn ??= _connectSupabase(accessToken).whenComplete(() {
      _signIn = null;
    });
  }

  Future<void> _connectSupabase(String accessToken) async {
    await _restoration;
    if (_closed) return;
    final result = await _request(
      'sessions/supabase',
      body: const {},
      upstreamToken: accessToken,
    );
    await _commitSession(result, preserveSameAccount: true);
  }

  Future<void> _connect(String code) async {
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
    await _commitSession(result);
  }

  Future<void> _commitSession(
    _Json result, {
    bool preserveSameAccount = false,
  }) async {
    if (_closed) return;
    final token = result['token'] as String;
    final id = result['user']['id'] as String;
    await sessionStore?.write(
      jsonEncode({'token': token, 'device': _deviceKey, 'id': id}),
    );
    if (_closed) return;
    _token = token;
    final accountChanged = supportId != id;
    supportId = id;
    _restoreFailure = null;
    if (!preserveSameAccount || accountChanged) {
      _billing?.setSession(id, subscription: result['subscription']);
    }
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

class ParentAccount extends StatefulWidget {
  const ParentAccount({super.key, required this.connection, this.openChild});
  final CommunityConnection connection;
  final VoidCallback? openChild;
  @override
  State<ParentAccount> createState() => _ParentAccountState();
}

class _ParentAccountState extends State<ParentAccount> {
  final code = TextEditingController();
  IcareRequestFailure? error;
  bool busy = false;
  bool get _isIOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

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
      final inviteCode = result['code'] as String;
      final expiry = DateTime.parse(result['expiresAt'] as String).toLocal();
      final time =
          '${expiry.hour.toString().padLeft(2, '0')}:${expiry.minute.toString().padLeft(2, '0')}';
      final instructions = _isIOS
          ? '자녀의 Android 기기에서 이 코드를 입력하세요.'
          : familyLinkQrAvailable
          ? '자녀 기기에서 QR을 스캔하거나 이 코드를 입력하세요.'
          : '자녀 기기에서 이 코드를 입력하세요.';
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('자녀 연결 코드'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$instructions $time까지 사용할 수 있어요.'),
              const SizedBox(height: 12),
              if (familyLinkQrAvailable) ...[
                Center(child: FamilyLinkQr(inviteCode)),
                const SizedBox(height: 12),
              ],
              SelectableText(inviteCode),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  Clipboard.setData(ClipboardData(text: inviteCode)),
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
      if (mounted) setState(() => error = IcareRequestFailure.from(e));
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
        if (mounted) code.clear();
      }
    } catch (e) {
      if (mounted) setState(() => error = IcareRequestFailure.from(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.connection.supportId;
    final openChild = _isIOS ? null : widget.openChild;
    final failure = error;
    final notice = failure == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: 8),
            child: androidRecoveryEnabled
                ? RecoveryNotice.forFailure(
                    failure,
                    title: id == null ? '로그인하지 못했어요' : '연결 코드를 발급하지 못했어요',
                  )
                : Semantics(liveRegion: true, child: Text(failure.message)),
          );
    return ListView(
      primary: false,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 95),
      children: [
        const IcareScreenHeading('내 정보'),
        const SizedBox(height: 22),
        if (id == null) ...[
          IcareInsetGroup(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '부모 테스트 계정 연결',
                      style: lettering(19, weight: FontWeight.w700),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: code,
                      obscureText: true,
                      onSubmitted: (_) => connect(),
                      decoration: const InputDecoration(labelText: '테스트 접속 코드'),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: busy ? null : connect,
                      child: Text(busy ? '연결 중…' : '로그인'),
                    ),
                  ],
                ),
              ),
            ],
          ),
          ?notice,
          if (openChild != null) ...[
            const SizedBox(height: 20),
            IcareInsetGroup(
              children: [
                IcareInsetAction(
                  icon: Icons.phone_android_rounded,
                  title: '자녀 화면 열기',
                  subtitle: '받은 가족 코드 입력하기',
                  onTap: openChild,
                ),
              ],
            ),
          ],
        ] else ...[
          const _AccountSectionTitle('가족 연결'),
          IcareInsetGroup(
            children: [
              IcareInsetAction(
                icon: Icons.link_rounded,
                title: '자녀 연결 코드 발급',
                subtitle: _isIOS
                    ? '자녀의 Android 기기에 입력할 가족 코드'
                    : '자녀 기기에 입력할 가족 코드',
                onTap: busy ? null : inviteChild,
              ),
              if (openChild != null)
                IcareInsetAction(
                  icon: Icons.phone_android_rounded,
                  title: '자녀 화면 열기',
                  onTap: openChild,
                ),
            ],
          ),
          ?notice,
          if (widget.connection.billing case final billing?) ...[
            const SizedBox(height: 22),
            const _AccountSectionTitle('이용권'),
            BillingAccountCard(
              key: ValueKey(billing.sessionVersion),
              data: billing,
            ),
          ],
          const SizedBox(height: 22),
          const _AccountSectionTitle('지원'),
          IcareInsetGroup(
            children: [
              ExpansionTile(
                shape: const Border(),
                collapsedShape: const Border(),
                expansionAnimationStyle: MediaQuery.disableAnimationsOf(context)
                    ? AnimationStyle.noAnimation
                    : null,
                leading: Icon(
                  Icons.badge_outlined,
                  size: 21,
                  color: Palette.of(context).brand,
                ),
                title: Text(
                  '지원용 계정 ID',
                  style: lettering(16, weight: FontWeight.w700),
                ),
                expandedAlignment: Alignment.centerLeft,
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                children: [
                  SelectableText(id),
                  TextButton.icon(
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
                ],
              ),
            ],
          ),
        ],
        const AccountSettingsEntry(),
      ],
    );
  }
}

class _AccountSectionTitle extends StatelessWidget {
  const _AccountSectionTitle(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: Semantics(
      header: true,
      child: Text(label, style: lettering(17, weight: FontWeight.w700)),
    ),
  );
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

class _CommunityLoad {
  Future<_Json>? future;
  Future<_Json>? _pending;
  _Json? lastData;

  bool get loading => _pending != null;

  Future<void> refresh(Future<_Json> Function() read) async {
    final request = _pending ?? read();
    future = _pending = request;
    try {
      final data = await request;
      if (identical(_pending, request)) lastData = data;
    } catch (error) {
      if (identical(_pending, request) && !_recoverable(error)) {
        lastData = null;
      }
    } finally {
      if (identical(_pending, request)) _pending = null;
    }
  }

  void reset() {
    future = _pending = null;
    lastData = null;
  }

  // Keep data on a transient connection error. New access or visibility
  // errors must take effect immediately, including deleted or hidden posts.
  static bool _recoverable(Object error) =>
      error is IcareRequestFailure &&
      (error.statusCode == null ||
          error.statusCode == 429 ||
          error.statusCode! >= 500);
}

List<String> _communityTags(_Json post) {
  final value = post['tags'];
  if (value is! List) return const [];
  return value
      .whereType<String>()
      .map((tag) => tag.trim())
      .where((tag) => tag.isNotEmpty)
      .toSet()
      .toList();
}

class _CommunityStatus extends StatelessWidget {
  const _CommunityStatus(this.message, {this.action, this.onPressed});

  static Widget failure({
    required Object error,
    required String title,
    required Future<void> Function() onRetry,
    String? previousContent,
    String? previousTitle,
  }) {
    if (androidRecoveryEnabled) {
      return RecoveryNotice.forFailure(
        IcareRequestFailure.from(error),
        title: title,
        previousContent: previousContent,
        onRetry: onRetry,
      );
    }
    return _CommunityStatus(
      previousContent == null
          ? error.toString()
          : '${previousTitle ?? title}. $previousContent',
      action: '다시 불러오기',
      onPressed: onRetry,
    );
  }

  final String message;
  final String? action;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(message, style: lettering(15, color: Palette.of(context).muted)),
          if (action case final label?)
            TextButton(onPressed: onPressed, child: Text(label)),
        ],
      ),
    ),
  );
}

class _ConnectedCommunityState extends State<ConnectedCommunity> {
  final _load = _CommunityLoad();
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  bool _showSearch = false;

  bool get _activeAccount =>
      widget.supportId != null &&
      widget.supportId == widget.connection.supportId;

  @override
  void initState() {
    super.initState();
    unawaited(_reload());
  }

  @override
  void didUpdateWidget(ConnectedCommunity old) {
    super.didUpdateWidget(old);
    if (old.connection != widget.connection ||
        old.supportId != widget.supportId) {
      _load.reset();
      _searchFocus.unfocus();
      _search.clear();
      _showSearch = false;
      unawaited(_reload());
    } else if (!old.visible && widget.visible) {
      unawaited(_reload());
    } else if (old.visible && !widget.visible) {
      _searchFocus.unfocus();
    }
  }

  @override
  void dispose() {
    _load.reset();
    _searchFocus.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _reload() => _activeAccount && widget.visible
      ? _load.refresh(
          () => widget.connection._request(
            'posts',
            query: const {'source': 'live'},
          ),
        )
      : Future.value();

  Future<void> _refresh() {
    if (!_activeAccount || !widget.visible) return Future.value();
    final request = _reload();
    setState(() {});
    return request;
  }

  Future<void> open(_Json post) async {
    final connection = widget.connection;
    final account = widget.supportId;
    if (account == null || connection.supportId != account) return;
    _searchFocus.unfocus();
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
      await _refresh();
    }
  }

  Future<void> _writePost() async {
    final connection = widget.connection;
    final account = widget.supportId;
    if (account == null ||
        !_activeAccount ||
        connection.role != 'parent' ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    _searchFocus.unfocus();
    final created = await _CommunityComposePage.open(
      context,
      connection: connection,
      supportId: account,
    );
    if (created != true ||
        !mounted ||
        widget.connection != connection ||
        widget.supportId != account ||
        !_activeAccount) {
      return;
    }
    _search.clear();
    _showSearch = false;
    _load.reset();
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('게시글을 등록했어요.')));
    await _refresh();
  }

  void _toggleSearch() {
    setState(() {
      _showSearch = !_showSearch;
      if (!_showSearch) _search.clear();
    });
    if (_showSearch) {
      _searchFocus.requestFocus();
    } else {
      _searchFocus.unfocus();
    }
  }

  bool _matches(_Json post, List<String> words) {
    final text = [
      post['title'] as String,
      post['authorAlias'] as String,
      ..._communityTags(post),
    ].join(' ').toLowerCase();
    return words.every(text.contains);
  }

  Widget _searchField() => Padding(
    padding: const EdgeInsets.only(top: 10, bottom: 8),
    child: TextField(
      controller: _search,
      focusNode: _searchFocus,
      textInputAction: TextInputAction.search,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        labelText: '제목, 작성자, 주제 검색',
        filled: true,
        fillColor: Palette.of(context).white,
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: _search.text.isEmpty
            ? null
            : IconButton(
                tooltip: '검색어 지우기',
                onPressed: () => setState(_search.clear),
                icon: const Icon(Icons.cancel_outlined),
              ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<_Json>(
    key: ValueKey((widget.connection, widget.supportId)),
    future: _load.future,
    builder: (context, result) {
      final active = _activeAccount;
      final canWrite = active && widget.connection.role == 'parent';
      final data = active ? result.data ?? _load.lastData : null;
      final all = (data?['posts'] as List?)?.cast<_Json>() ?? const [];
      final words = _search.text.trim().toLowerCase().split(RegExp(r'\s+'));
      final searching = _showSearch && _search.text.trim().isNotEmpty;
      final shown = searching
          ? all.where((post) => _matches(post, words)).toList()
          : all;

      final list = ListView.builder(
        primary: false,
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 95),
        itemCount: shown.length + 1,
        itemBuilder: (context, index) {
          if (index > 0) {
            final post = shown[index - 1];
            return Material(
              color: Palette.of(context).white,
              clipBehavior: Clip.antiAlias,
              borderRadius: BorderRadius.vertical(
                top: index == 1 ? const Radius.circular(16) : Radius.zero,
                bottom: index == shown.length
                    ? const Radius.circular(16)
                    : Radius.zero,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (index > 1)
                    Divider(
                      height: 1,
                      indent: 16,
                      endIndent: 16,
                      color: Palette.of(context).line,
                    ),
                  CommunityListRow(
                    title: post['title'] as String,
                    byline: post['authorAlias'] as String,
                    tags: _communityTags(post),
                    authorBadge: BillingPlanId.parsePaidBadge(
                      post['authorBadge'],
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    onTap: () => open(post),
                  ),
                ],
              ),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              IcareScreenHeading(
                '커뮤니티',
                action: active
                    ? Row(
                        children: [
                          if (_showSearch || all.length > 1)
                            IconButton(
                              tooltip: _showSearch ? '검색 닫기' : '글 검색',
                              icon: Icon(
                                _showSearch
                                    ? Icons.close_rounded
                                    : Icons.search_rounded,
                              ),
                              onPressed: _toggleSearch,
                            ),
                          IconButton(
                            tooltip: _load.loading ? '새로고치는 중' : '새로고침',
                            icon: const Icon(Icons.refresh_rounded),
                            onPressed: _load.loading ? null : _refresh,
                          ),
                        ],
                      )
                    : null,
              ),
              if (active && _showSearch) _searchField(),
              if (canWrite)
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    onPressed: _writePost,
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('글 쓰기'),
                  ),
                ),
              const SizedBox(height: 12),
              if (shown.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Semantics(
                    container: true,
                    liveRegion: searching,
                    child: Text(
                      searching
                          ? '검색 결과 ${shown.length}개'
                          : '게시글 ${shown.length}개',
                      style: lettering(
                        14,
                        color: Palette.of(context).muted,
                        weight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              if (!active)
                _CommunityStatus(
                  '보호자 계정으로 로그인하면 커뮤니티 글을 읽을 수 있어요.',
                  action: '내 정보에서 로그인',
                  onPressed: widget.openAccount,
                )
              else if (result.hasError)
                _CommunityStatus.failure(
                  error: result.error!,
                  title: '게시글을 불러오지 못했어요',
                  previousTitle: '최신 글을 불러오지 못했어요',
                  previousContent: data == null ? null : '이전 목록을 표시하고 있어요.',
                  onRetry: _refresh,
                )
              else if (data == null && _load.loading)
                const Padding(
                  padding: EdgeInsets.only(top: 28),
                  child: Center(
                    child: CircularProgressIndicator(
                      semanticsLabel: '게시글 불러오는 중',
                    ),
                  ),
                )
              else if (data != null && all.isEmpty)
                const _CommunityStatus('아직 게시글이 없어요.'),
              if (searching && all.isNotEmpty && shown.isEmpty)
                _CommunityStatus(
                  '검색 결과가 없어요.',
                  action: '전체 글 보기',
                  onPressed: () => setState(_search.clear),
                ),
            ],
          );
        },
      );
      return active
          ? RefreshIndicator(
              onRefresh: _refresh,
              semanticsLabel: '커뮤니티 글 새로고침',
              child: list,
            )
          : list;
    },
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
  final _load = _CommunityLoad();

  bool get _activeAccount => widget.connection.supportId == widget.supportId;

  @override
  void initState() {
    super.initState();
    if (_activeAccount) unawaited(_reload());
  }

  @override
  void dispose() {
    _load.reset();
    super.dispose();
  }

  Future<void> _reload() => _load.refresh(
    () => widget.connection._request(
      widget.path,
      query: const {'source': 'live'},
    ),
  );

  Future<void> _refresh() {
    if (!_activeAccount) return Future.value();
    final request = _reload();
    setState(() {});
    return request;
  }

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

  Future<void> _writeComment() async {
    if (!_activeAccount ||
        widget.connection.role != 'parent' ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    final created = await _CommunityComposePage.open(
      context,
      connection: widget.connection,
      supportId: widget.supportId,
      postPath: widget.path,
    );
    if (created != true || !mounted || !_activeAccount) return;
    _load.reset();
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('댓글을 등록했어요.')));
    await _refresh();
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
        future: _load.future,
        builder: (context, result) {
          final item = result.data ?? _load.lastData;
          return CommunityPostPage(
            onRefresh: _refresh,
            refreshing: _load.loading,
            onReport: item == null
                ? null
                : () => report('${widget.path}/reports'),
            content: item == null
                ? _placeholder(result)
                : _article(item, refreshError: result.error),
          );
        },
      );
    },
  );

  Widget _placeholder(AsyncSnapshot<_Json> result) =>
      result.hasError &&
          (androidRecoveryEnabled ||
              result.connectionState == ConnectionState.done)
      ? Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: _CommunityStatus.failure(
            error: result.error!,
            title: '글을 불러오지 못했어요',
            onRetry: _refresh,
          ),
        )
      : const Center(
          child: CircularProgressIndicator(semanticsLabel: '글 불러오는 중'),
        );

  Widget _article(_Json item, {required Object? refreshError}) {
    final comments = (item['commentItems'] as List? ?? []).cast<_Json>();
    return CommunityPostArticle(
      title: item['title'] as String,
      byline: item['authorAlias'] as String,
      authorBadge: BillingPlanId.parsePaidBadge(item['authorBadge']),
      body: item['body'] as String,
      tags: _communityTags(item),
      onWriteComment: widget.connection.role == 'parent' ? _writeComment : null,
      notice: refreshError != null
          ? _CommunityStatus.failure(
              error: refreshError,
              title: '글을 새로 불러오지 못했어요',
              previousContent: '이전 내용을 표시하고 있어요.',
              onRetry: _refresh,
            )
          : null,
      comments: [
        for (final (index, comment) in comments.indexed)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  child: KoreanText(
                    comment['body'] as String,
                    style: lettering(16, weight: FontWeight.w400, height: 1.62),
                  ),
                ),
              ),
              PopupMenuButton<VoidCallback>(
                tooltip: '${index + 1}번째 댓글 더보기',
                icon: Icon(Icons.more_horiz, color: Palette.of(context).muted),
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
      ],
    );
  }
}

class _CommunityComposePage extends StatefulWidget {
  const _CommunityComposePage({
    required this.connection,
    required this.supportId,
    this.postPath,
  });

  final CommunityConnection connection;
  final String supportId;
  final String? postPath;

  static Future<bool?> open(
    BuildContext context, {
    required CommunityConnection connection,
    required String supportId,
    String? postPath,
  }) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Navigator.of(context).push<bool>(
      PageRouteBuilder(
        pageBuilder: (_, _, _) => _CommunityComposePage(
          connection: connection,
          supportId: supportId,
          postPath: postPath,
        ),
        transitionDuration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 260),
        reverseTransitionDuration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 180),
        transitionsBuilder: (_, animation, _, child) {
          if (reduceMotion) return child;
          final reveal = animation.drive(
            CurveTween(curve: Curves.easeOutCubic),
          );
          return FadeTransition(
            opacity: reveal,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0, .035),
                end: Offset.zero,
              ).animate(reveal),
              child: ScaleTransition(
                scale: Tween(begin: .985, end: 1.0).animate(reveal),
                alignment: Alignment.bottomCenter,
                child: child,
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  State<_CommunityComposePage> createState() => _CommunityComposePageState();
}

class _CommunityComposePageState extends State<_CommunityComposePage> {
  static const _titleLimit = 100;
  static const _postLimit = 4000;
  static const _commentLimit = 1000;

  final _title = TextEditingController();
  final _body = TextEditingController();
  bool _submitting = false;
  IcareRequestFailure? _failure;
  (String, String)? _lastSubmission;
  String? _requestKey;

  bool get _isPost => widget.postPath == null;
  int get _bodyLimit => _isPost ? _postLimit : _commentLimit;
  bool get _active =>
      !widget.connection._closed &&
      widget.connection.role == 'parent' &&
      widget.connection.supportId == widget.supportId;

  bool get _valid {
    final title = _title.text.trim();
    final body = _body.text.trim();
    return (!_isPost ||
            (title.isNotEmpty && title.runes.length <= _titleLimit)) &&
        body.isNotEmpty &&
        body.runes.length <= _bodyLimit;
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  void _onEdited(String _) => setState(() => _failure = null);

  Future<void> _submit() async {
    if (_submitting || !_active || !_valid) return;
    final title = _title.text.trim();
    final body = _body.text.trim();
    if (_lastSubmission != (title, body)) {
      _lastSubmission = (title, body);
      _requestKey = CommunityConnection._testDeviceKey();
    }
    final postPath = widget.postPath;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _submitting = true;
      _failure = null;
    });
    try {
      await widget.connection._request(
        postPath == null ? 'posts' : '$postPath/comments',
        body: {if (_isPost) 'title': title, 'body': body},
        idempotencyKey: _requestKey,
      );
      if (!mounted) return;
      if (_active) {
        Navigator.of(context).pop(true);
      } else {
        setState(() => _submitting = false);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _failure = IcareRequestFailure.from(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.connection,
    builder: (context, _) {
      final enabled = _active && !_submitting;
      final reduceMotion = MediaQuery.disableAnimationsOf(context);
      final titleTooLong = _title.text.trim().runes.length > _titleLimit;
      final bodyTooLong = _body.text.trim().runes.length > _bodyLimit;
      final message = _active
          ? _failure?.message
          : _PostPageState._sessionChanged;
      return PopScope(
        canPop: !_submitting,
        child: Scaffold(
          appBar: AppBar(title: Text(_isPost ? '글 쓰기' : '댓글 쓰기')),
          body: SafeArea(
            top: false,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              children: [
                if (_isPost)
                  TextField(
                    controller: _title,
                    textInputAction: TextInputAction.next,
                    enabled: enabled,
                    maxLength: _titleLimit,
                    onChanged: _onEdited,
                    decoration: InputDecoration(
                      labelText: '제목',
                      errorText: titleTooLong ? '제목은 100자까지 입력할 수 있어요.' : null,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                if (_isPost) const SizedBox(height: 12),
                TextField(
                  controller: _body,
                  keyboardType: TextInputType.multiline,
                  enabled: enabled,
                  minLines: _isPost ? 7 : 4,
                  maxLines: 12,
                  maxLength: _bodyLimit,
                  onChanged: _onEdited,
                  decoration: InputDecoration(
                    labelText: _isPost ? '내용' : '댓글 내용',
                    alignLabelWithHint: true,
                    errorText: bodyTooLong ? '$_bodyLimit자까지 입력할 수 있어요.' : null,
                    border: const OutlineInputBorder(),
                  ),
                ),
                if (message != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8, bottom: 4),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        message,
                        style: lettering(
                          14,
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: enabled && _valid ? _submit : null,
                  child: Semantics(
                    liveRegion: _submitting,
                    child: AnimatedSwitcher(
                      duration: reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 150),
                      child: _submitting
                          ? Row(
                              key: const ValueKey('submitting'),
                              mainAxisSize: MainAxisSize.min,
                              spacing: 8,
                              children: [
                                if (!reduceMotion)
                                  const SizedBox.square(
                                    dimension: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                const Text('등록 중…'),
                              ],
                            )
                          : Text(
                              _isPost ? '글 등록' : '댓글 등록',
                              key: const ValueKey('ready'),
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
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
  IcareRequestFailure? error;
  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy || reason.text.trim().isEmpty) return;
    if (widget.connection.supportId != widget.supportId) {
      setState(
        () => error = const IcareRequestFailure(_PostPageState._sessionChanged),
      );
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
          error = IcareRequestFailure.from(e);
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
          if (error case final failure?)
            if (androidRecoveryEnabled)
              RecoveryNotice.forFailure(failure, title: '신고를 접수하지 못했어요')
            else
              Text(failure.message),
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
