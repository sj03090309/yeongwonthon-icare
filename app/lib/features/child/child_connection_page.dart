import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../platform/activity_batch.dart';
import '../../platform/activity_collector.dart';
import '../../platform/app_policy_bridge.dart';
import '../../platform/collection_bridge.dart';
import '../../platform/device_bridge.dart';
import '../parent_home/community_connection.dart';
import '../parent_home/design.dart';
import '../parent_home/recovery_notice.dart';
import '../parent_home/request_failure.dart';
import '../parent_home/session_store.dart';
import 'family_link_qr.dart';

enum _ChildStage {
  restoring('기기 상태를 확인하고 있어요', '가족 연결과 공유 설정을 불러오는 중이에요.', Icons.sync_rounded),
  signedOut(
    '먼저 접속해 주세요',
    '받은 테스트 접속 코드를 입력해 주세요.',
    Icons.person_outline_rounded,
  ),
  needsRetry(
    '연결 상태를 확인해 주세요',
    '가족 연결 상태를 확인하지 못했어요.',
    Icons.info_outline_rounded,
  ),
  needsFamily(
    '부모님과 연결하기',
    '부모님이 보내 준 가족 연결 코드를 입력해 주세요.',
    Icons.group_outlined,
  ),
  withdrawing(
    '이 기기의 공유를 멈췄어요',
    '공유 중단 요청을 서버에 다시 보내 주세요.',
    Icons.pause_rounded,
  ),
  withdrawn(
    '이용 기록 공유가 꺼졌어요',
    '다시 동의하면 사용한 앱의 이름, 분류, 사용시간과 날짜가 가족에게 보여요.',
    Icons.shield_outlined,
  ),
  unavailable(
    '이용 기록을 확인할 수 없어요',
    '앱 이용 기록을 읽을 수 있는지 확인하지 못했어요.',
    Icons.info_outline_rounded,
  ),
  androidOnly(
    '전송을 지원하지 않는 기기예요',
    '앱 이용 기록 전송은 Android 기기에서 지원해요.',
    Icons.info_outline_rounded,
  ),
  needsPermission(
    '사용 기록을 볼 수 있게 해 주세요',
    '설정에서 아이케어의 ‘사용정보 접근’을 허용해 주세요.',
    Icons.key_outlined,
  ),
  ready(
    '이용 기록을 보낼 수 있어요',
    '최근 7일의 앱 이용 기록을 가족에게 보내요.',
    Icons.stacked_bar_chart_rounded,
  ),
  sharing(
    '자동 공유가 켜져 있어요',
    '최근 7일의 기록을 지금 보낼 수도 있어요.',
    Icons.stacked_bar_chart_rounded,
  );

  const _ChildStage(this.title, this.description, this.icon);
  final String title, description;
  final IconData icon;
}

class ChildConnectionPage extends StatefulWidget {
  const ChildConnectionPage({
    super.key,
    required this.connection,
    this.disposeConnection = false,
    this.deviceBridge,
  });
  final CommunityConnection connection;
  final bool disposeConnection;
  final DeviceBridge? deviceBridge;

  static Future<void> open(BuildContext context, {required String apiBase}) {
    if (ModalRoute.of(context)?.isCurrent == false) return Future.value();
    final connection = CommunityConnection(
      apiBase,
      role: 'child',
      childEnrollmentEnabled: familyLinkQrAvailable,
      sessionStore: familyLinkQrAvailable
          ? SecureSessionStore('$apiBase#child')
          : null,
    );
    return Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ChildConnectionPage(
          connection: connection,
          disposeConnection: true,
        ),
      ),
    );
  }

  @override
  State<ChildConnectionPage> createState() => _ChildConnectionPageState();
}

class _ChildConnectionPageState extends State<ChildConnectionPage>
    with WidgetsBindingObserver {
  static const _sharingExplanation =
      '공유를 켜면 사용한 앱의 이름, 분류, 사용시간과 날짜가 가족에게 보여요. 대화나 입력한 글은 공유하지 않아요.';
  late final DeviceBridge bridge = widget.deviceBridge ?? DeviceBridge();
  static final batchBuilder = UsageBatchBuilder();
  final accessCode = TextEditingController();
  final inviteCode = TextEditingController();
  final displayName = TextEditingController();
  bool busy = false;
  bool consent = false;
  bool joined = false;
  bool familyLoaded = false;
  bool restoring = true;
  Object? error;
  Map<String, dynamic> capabilities = {};
  bool sending = false;
  bool _syncingPolicy = false;
  String? _policyMessage;

  Future<void> _syncAppPolicies() async {
    setState(() {
      _syncingPolicy = true;
      _policyMessage = null;
    });
    try {
      final profile = await widget.connection.get('me');
      if (profile['role'] != 'child' ||
          profile['family'] is! Map ||
          profile['scopes'] is! List ||
          !(profile['scopes'] as List).contains('usage')) {
        await AppPolicyBridge().clear();
        throw StateError('가족 연결과 공유 동의를 확인해 주세요.');
      }
      final child = widget.connection.supportId;
      final scope = widget.connection.activityScope;
      if (child == null || scope == null) throw StateError('세션을 확인해 주세요.');
      final status = await CollectionBridge(
        widget.connection.base.toString(),
        child,
        scope: scope,
      ).status();
      if (status['enabled'] != true || status['epoch'] is! String) {
        throw StateError('동의를 확인해 주세요.');
      }
      final response = await widget.connection.get('me/app-policies');
      if (response['policies'] is! List) {
        throw const FormatException('잘못된 정책 응답');
      }
      final result = await AppPolicyBridge().apply(
        response['policies'] as List,
        scope: scope,
        epoch: status['epoch'] as String,
      );
      final results = result['results'];
      final failures = result['releaseFailures'];
      final allApplied =
          results is List &&
          results.every(
            (item) =>
                item is Map &&
                (item['status'] == 'blocked' || item['status'] == 'allowed'),
          ) &&
          failures is List &&
          failures.isEmpty;
      if (mounted) {
        setState(
          () => _policyMessage = result['managed'] != true
              ? '기기 소유자 권한이 없어 앱 제한을 적용할 수 없어요.'
              : allApplied
              ? '앱 사용 설정을 기기에 반영했어요.'
              : '일부 설정을 적용하지 못했어요. 시간 제한은 아직 지원하지 않아요.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              _policyMessage = '앱 사용 설정을 반영하지 못했어요. 기기 관리 권한과 연결 상태를 확인해 주세요.',
        );
      }
    } finally {
      if (mounted) setState(() => _syncingPolicy = false);
    }
  }

  int uploadGeneration = 0;
  ({String message, bool confirmed})? _uploadResult;
  IcareRequestFailure? _uploadFailure;
  String? revocationKey;
  bool withdrawalPending = false;
  ({bool enabled, int pendingBatches})? _collectionStatus;
  int _statusGeneration = 0;
  DateTime? _lastManualSend;

  bool get supportsUsage => capabilities['usageQuerySupported'] == true;
  bool get usageAccess => capabilities['usageAccess'] == true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _restore();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshCapabilities());
      unawaited(_refreshCollectionStatus());
      if (withdrawalPending && widget.connection.supportId != null) {
        unawaited(_perform(() => _sendWithdrawal(begin: false)));
      }
    }
  }

  Future<void> _refreshCapabilities() async {
    try {
      final updated = await bridge.getCapabilities();
      if (mounted) setState(() => capabilities = updated);
    } on PlatformException {
      if (mounted) setState(() => capabilities = {});
    }
  }

  Future<void> _refreshCollectionStatus() async {
    final connection = widget.connection;
    final scope = connection.activityScope;
    if (!bridge.isAndroid || !familyLoaded || !joined || scope == null) return;
    final generation = ++_statusGeneration;
    ({bool enabled, int pendingBatches})? snapshot;
    try {
      final state = await bridge.getCollectionStatus(
        base: connection.base.toString(),
        childId: connection.supportId,
        scope: scope,
      );
      if (state
          case {
            'enabled': final bool enabled,
            'pendingBatches': final int pendingBatches,
          }
          when state['lastError'] == null) {
        snapshot = (enabled: enabled, pendingBatches: pendingBatches);
      }
    } on PlatformException {
      // A status lookup can fail independently of family or consent checks.
    }
    if (!mounted ||
        generation != _statusGeneration ||
        scope != connection.activityScope) {
      return;
    }
    setState(() => _collectionStatus = snapshot);
  }

  Future<void> _restore({bool retry = false}) async {
    if (retry) {
      if (restoring) return;
      setState(() => restoring = true);
    }
    try {
      await _refreshCapabilities();
      if (retry) {
        await widget.connection.retryRestore();
      } else {
        await widget.connection.restore();
      }
      if (widget.connection.supportId != null) await _loadFamily();
    } catch (e) {
      if (mounted) error = e;
    } finally {
      if (mounted) {
        setState(() => restoring = false);
        unawaited(_refreshCollectionStatus());
      }
    }
  }

  Future<void> _loadFamily() async {
    await _readFamily();
    if (bridge.isAndroid) await _sendWithdrawal(begin: false);
  }

  Future<void> _readFamily() async {
    final me = await widget.connection.get('me');
    joined = me['family'] != null;
    consent = (me['scopes'] as List? ?? []).contains('usage');
    familyLoaded = true;
  }

  Future<void> _sendWithdrawal({required bool begin}) async {
    final response = await widget.connection.withdrawActivityConsent(
      bridge,
      begin: begin,
    );
    if (response == 'UNSUPPORTED') {
      if (begin) {
        const message = '기기의 수집 동의 설정을 확인할 수 없어요.';
        if (androidRecoveryEnabled) throw const IcareRequestFailure(message);
        throw const FormatException(message);
      }
      return;
    }
    withdrawalPending = response != 'ACKNOWLEDGED' && response != 'NO_PENDING';
    if (response == 'ACKNOWLEDGED' || response == 'SESSION_EXPIRED') {
      consent = false;
      familyLoaded = false;
      await _readFamily();
    }
  }

  Future<void> _changeConsent(bool enabled) async {
    uploadGeneration++;
    sending = false;
    _uploadResult = null;
    _uploadFailure = null;
    _lastManualSend = null;
    if (bridge.isAndroid && !enabled) {
      await _sendWithdrawal(begin: true);
      return;
    }
    final key = enabled
        ? null
        : revocationKey ??= widget.connection.newConsentIntentKey();
    final result = await widget.connection.setUsageConsent(
      enabled,
      idempotencyKey: key,
    );
    if (result['duplicate'] == true) {
      await _readFamily();
    } else {
      consent = enabled;
    }
    revocationKey = null;
  }

  Future<void> _openUsageSettings() async {
    try {
      final response = await bridge.openUsageAccessSettings();
      if (mounted && response['opened'] != true) {
        setState(
          () => _setUploadResult('설정을 열 수 없어요. 기기 설정에서 사용정보 접근을 허용하세요.'),
        );
      }
    } on PlatformException {
      if (mounted) setState(() => _setUploadResult('기기의 사용정보 접근 설정을 열 수 없어요.'));
    }
  }

  void _setUploadResult(String message, {bool confirmed = false}) {
    _uploadResult = (message: message, confirmed: confirmed);
  }

  Future<void> _sendUsage() async {
    final account = widget.connection.activityScope;
    if (sending ||
        busy ||
        !joined ||
        !consent ||
        !usageAccess ||
        account == null) {
      return;
    }
    final generation = ++uploadGeneration;
    bool current() => mounted && generation == uploadGeneration;
    setState(() {
      sending = true;
      _uploadResult = null;
      _uploadFailure = null;
    });
    try {
      final me = await widget.connection.profile();
      final sinceProfile = Stopwatch()..start();
      if (!current()) return;
      if (account != widget.connection.activityScope) return;
      if (me['family'] == null ||
          !(me['scopes'] as List? ?? []).contains('usage')) {
        joined = me['family'] != null;
        consent = false;
        return;
      }
      final epoch = await bridge.prepareActivityUpload(account);
      if (!current()) return;
      if (epoch == null) {
        throw const FormatException('Missing Android queue epoch');
      }
      final retried = await widget.connection.sendActivity(
        bridge,
        scope: account,
        epoch: epoch,
      );
      if (!current()) return;
      final serverTime = me['serverTimeUtcMs'];
      final bound = serverTime is int
          ? serverTime + sinceProfile.elapsedMilliseconds
          : null;
      final sent = await ActivityCollector(bridge, batchBuilder).collect(
        latestUtcMs: bound,
        deviceId: account,
        consentVersion: 'v1',
        epoch: epoch,
        enqueue: (batchEpoch, batch) async {
          if (!current() || account != widget.connection.activityScope) {
            return EnqueueResult.disabled;
          }
          final uploaded = await widget.connection.sendActivity(
            bridge,
            scope: account,
            epoch: batchEpoch,
            batch: batch,
          );
          if (!current()) return EnqueueResult.disabled;
          return uploaded > 0 ? EnqueueResult.queued : EnqueueResult.duplicate;
        },
      );
      if (current()) {
        final confirmed = sent > 0 || retried > 0;
        if (confirmed) _lastManualSend = DateTime.now();
        _setUploadResult(
          sent > 0
              ? '이용 기록을 보냈어요.'
              : retried > 0
              ? '전송을 기다리던 이용 기록을 보냈어요.'
              : '보낼 수 있는 이용 기록이 아직 없어요.',
          confirmed: confirmed,
        );
      }
    } on PlatformException catch (e) {
      if (current()) {
        final message = switch (e.code) {
          'CLOCK_MISMATCH' => '\uAE30\uAE30 \uC2DC\uAC04\uACFC \uB0A0\uC9DC\uB97C \uD655\uC778\uD55C \uB4A4 \uB2E4\uC2DC \uC2DC\uB3C4\uD558\uC138\uC694.',
          'PERMISSION_REQUIRED' ||
          'PERMISSION_REVOKED' => '사용정보 접근을 허용한 뒤 다시 시도하세요.',
          'OS_DATA_UNAVAILABLE' => '기기에서 이용 기록을 읽을 수 없어요.',
          'UPLOAD_AUTH_REQUIRED' => '세션을 확인하려면 다시 시도하세요.',
          'UPLOAD_FORBIDDEN' => '가족 연결이나 수집 동의를 다시 확인하세요.',
          'WITHDRAWAL_PENDING' => '수집 동의 철회 요청을 먼저 보내 주세요.',
          'UPLOAD_REJECTED' =>
            '서버가 일부 이용 기록을 받지 못했어요. 기기 시간과 날짜를 확인한 뒤 다시 시도하세요.',
          'UPLOAD_CANCELLED' => '전송이 중단되었어요.',
          _ => '이용 기록을 보내지 못했어요. 다시 시도하세요.',
        };
        if (androidRecoveryEnabled) {
          _uploadFailure = IcareRequestFailure(
            message,
            kind: e.code == 'UPLOAD_FAILED'
                ? RecoveryKind.unexpected
                : RecoveryKind.informational,
          );
        } else {
          _setUploadResult(message);
        }
        if (e.code == 'WITHDRAWAL_PENDING') withdrawalPending = true;
        if (e.code == 'PERMISSION_REQUIRED' || e.code == 'PERMISSION_REVOKED') {
          await _refreshCapabilities();
        }
      }
    } catch (failure) {
      if (current()) {
        if (androidRecoveryEnabled) {
          _uploadFailure = IcareRequestFailure.from(failure);
        } else {
          _setUploadResult('이용 기록을 보내지 못했어요. 다시 시도하세요.');
        }
      }
    } finally {
      if (current()) {
        setState(() => sending = false);
        unawaited(_refreshCollectionStatus());
      }
    }
  }

  Future<void> _perform(
    Future<void> Function() action, {
    bool keepFailure = false,
  }) async {
    if (busy) return;
    setState(() {
      busy = true;
      if (!keepFailure) error = null;
    });
    try {
      await action();
      if (androidRecoveryEnabled && mounted) error = null;
    } catch (e) {
      if (mounted) error = e;
    } finally {
      if (mounted) {
        setState(() => busy = false);
        unawaited(_refreshCollectionStatus());
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    accessCode.dispose();
    inviteCode.dispose();
    displayName.dispose();
    if (widget.disposeConnection) widget.connection.dispose();
    super.dispose();
  }

  _ChildStage get _stage {
    if (restoring &&
        (!androidRecoveryEnabled || widget.connection.restoreFailure == null)) {
      return _ChildStage.restoring;
    }
    if (widget.connection.supportId == null) {
      if (!widget.connection.childEnrollmentEnabled) {
        return _ChildStage.signedOut;
      }
      return widget.connection.restoreFailure == null
          ? _ChildStage.needsFamily
          : _ChildStage.needsRetry;
    }
    if (!familyLoaded) return _ChildStage.needsRetry;
    if (!joined) return _ChildStage.needsFamily;
    if (withdrawalPending) return _ChildStage.withdrawing;
    if (!consent) return _ChildStage.withdrawn;
    if (!supportsUsage) {
      return bridge.isAndroid
          ? _ChildStage.unavailable
          : _ChildStage.androidOnly;
    }
    if (!usageAccess) return _ChildStage.needsPermission;
    return _collectionStatus?.enabled == true
        ? _ChildStage.sharing
        : _ChildStage.ready;
  }

  Future<void> _signIn() async {
    if (restoring) return;
    await _perform(() async {
      await widget.connection.signIn(accessCode.text.trim());
      accessCode.clear();
      await _loadFamily();
    });
  }

  Future<void> _joinFamily() => _perform(() async {
    final code = inviteCode.text.trim();
    if (code.isEmpty) throw const IcareRequestFailure('가족 연결 코드를 입력해 주세요.');
    final name = displayName.text.trim();
    final connection = widget.connection;
    if (connection.childEnrollmentEnabled && connection.supportId == null) {
      await connection.enrollChild(
        code,
        usageConsent: consent,
        displayName: name,
      );
      if (!mounted) return;
      await _loadFamily();
    } else {
      await connection.joinFamily(
        code,
        usageConsent: consent,
        displayName: name,
      );
      joined = true;
    }
    if (!mounted) return;
    inviteCode.clear();
    displayName.clear();
  });

  Future<void> _scanFamilyQr() async {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final code = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const FamilyLinkQrScanner()),
    );
    if (mounted && code != null && _stage == _ChildStage.needsFamily) {
      inviteCode.text = code;
    }
  }

  Widget _actionButton(
    String label,
    VoidCallback? onPressed, {
    bool secondary = false,
  }) {
    const minimumSize = Size(48, 48);
    final text = Text(label, textAlign: TextAlign.center);
    return SizedBox(
      width: double.infinity,
      child: secondary
          ? OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: minimumSize,
                foregroundColor: Palette.of(context).forest,
                side: BorderSide(color: Palette.of(context).brand),
              ),
              onPressed: onPressed,
              child: text,
            )
          : FilledButton(
              style: FilledButton.styleFrom(minimumSize: minimumSize),
              onPressed: onPressed,
              child: text,
            ),
    );
  }

  Widget? _stageAction(_ChildStage stage) => switch (stage) {
    _ChildStage.needsRetry => _actionButton(
      '가족 상태 다시 확인',
      busy ? null : () => _perform(_loadFamily),
    ),
    _ChildStage.withdrawing => _actionButton(
      '중단 요청 다시 보내기',
      busy ? null : () => _perform(() => _sendWithdrawal(begin: false)),
    ),
    _ChildStage.withdrawn => _actionButton(
      '다시 동의하기',
      busy ? null : () => _perform(() => _changeConsent(true)),
    ),
    _ChildStage.needsPermission => _actionButton(
      '설정 열기',
      busy ? null : _openUsageSettings,
    ),
    _ChildStage.ready || _ChildStage.sharing => _actionButton(
      '지금 기록 보내기',
      busy || sending ? null : _sendUsage,
      secondary: stage == _ChildStage.sharing,
    ),
    _ => null,
  };

  Widget _input(
    String label,
    TextEditingController controller, {
    bool obscure = false,
    int? maxLength,
    TextInputAction? inputAction,
    ValueChanged<String>? onSubmitted,
  }) => TextField(
    controller: controller,
    enabled: !busy && !restoring,
    obscureText: obscure,
    maxLength: maxLength,
    textInputAction: inputAction,
    onSubmitted: onSubmitted,
    decoration: InputDecoration(
      labelText: label,
      border: InputBorder.none,
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
    ),
  );

  Widget _accessForm() => _ChildSection(
    footer: '접속한 다음 부모님의 가족 연결 코드를 입력해요.',
    children: [
      _input(
        '테스트 접속 코드',
        accessCode,
        obscure: true,
        inputAction: TextInputAction.done,
        onSubmitted: (_) => _signIn(),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: _actionButton(
          busy ? '접속 중…' : '접속',
          busy || restoring ? null : _signIn,
        ),
      ),
    ],
  );

  Widget _familyForm() => _ChildSection(
    children: [
      _input('가족 연결 코드', inviteCode, inputAction: TextInputAction.next),
      if (familyLinkQrAvailable)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: _actionButton(
            'QR 코드로 입력',
            busy ? null : _scanFamilyQr,
            secondary: true,
          ),
        ),
      const _ChildDivider(),
      _input('가족에게 보여 줄 이름 (선택)', displayName, maxLength: 30),
      const _ChildDivider(),
      CheckboxListTile(
        value: consent,
        onChanged: busy
            ? null
            : (value) => setState(() => consent = value ?? false),
        controlAffinity: ListTileControlAffinity.leading,
        contentPadding: const EdgeInsets.fromLTRB(8, 4, 12, 8),
        title: Text(
          '앱 이용 기록 공유에 동의해요',
          style: lettering(15, weight: FontWeight.w700),
        ),
        subtitle: Text(
          _sharingExplanation,
          style: lettering(14, color: Palette.of(context).muted),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
        child: _actionButton(
          busy ? '연결 중…' : '가족 연결',
          busy || !consent ? null : _joinFamily,
        ),
      ),
    ],
  );

  Widget _deviceState(BuildContext context) {
    final stage = _stage;
    final canShare = stage == _ChildStage.ready || stage == _ChildStage.sharing;
    return _ChildSection(
      title: '기기 상태',
      children: [
        const _ChildStatusRow('가족 연결', '연결됨'),
        if (joined && consent && !withdrawalPending) ...[
          const _ChildDivider(),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                _actionButton(
                  _syncingPolicy ? '앱 설정 확인 중…' : '앱 사용 설정 동기화',
                  _syncingPolicy ? null : _syncAppPolicies,
                  secondary: true,
                ),
                if (_policyMessage != null) Text(_policyMessage!),
              ],
            ),
          ),
        ],
        if (canShare && (_collectionStatus?.pendingBatches ?? 0) > 0) ...[
          const _ChildDivider(),
          const _ChildStatusRow('전송 대기', '보낼 기록이 있어요'),
        ],
        if (_lastManualSend case final sent? when canShare) ...[
          const _ChildDivider(),
          _ChildStatusRow(
            '최근 직접 보낸 시각',
            '${sent.month}월 ${sent.day}일 '
                '${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(sent))}',
          ),
        ],
      ],
    );
  }

  Widget _sharing() => _ChildSection(
    title: '공유 범위',
    children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          _sharingExplanation,
          style: lettering(14, color: Palette.of(context).muted),
        ),
      ),
      if (joined && consent && !withdrawalPending) ...[
        const _ChildDivider(),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
            onPressed: busy
                ? null
                : () => _perform(() => _changeConsent(false)),
            child: const Text('수집 동의 철회'),
          ),
        ),
      ],
    ],
  );

  Widget _overview(_ChildStage stage) {
    if (androidRecoveryEnabled) {
      if (widget.connection.restoreFailure case final failure?
          when widget.connection.supportId == null) {
        return RecoveryNotice.forFailure(
          failure,
          title: '연결된 계정을 확인하지 못했어요',
          onRetry: busy ? null : () => _restore(retry: true),
        );
      }
      if (stage == _ChildStage.needsRetry) {
        return RecoveryNotice.forFailure(
          IcareRequestFailure.from(error ?? IcareRequestFailure.unexpected),
          title: '가족 연결 상태를 확인하지 못했어요',
          onRetry: () => _perform(_loadFamily, keepFailure: true),
          retryLabel: '가족 상태 다시 확인',
          retryingLabel: '가족 상태 확인 중…',
        );
      }
    }
    return _ChildOverview(stage: stage, action: _stageAction(stage));
  }

  @override
  Widget build(BuildContext context) {
    final stage = _stage;
    final canGoBack = Navigator.canPop(context);
    final rawError = androidRecoveryEnabled ? null : error?.toString();
    final statusMessage =
        rawError ?? (sending ? '기록 보내는 중…' : _uploadResult?.message);
    return Scaffold(
      backgroundColor: Palette.of(context).paper,
      appBar: canGoBack
          ? AppBar(
              backgroundColor: Palette.of(context).paper,
              foregroundColor: Palette.of(context).ink,
              surfaceTintColor: Colors.transparent,
              scrolledUnderElevation: 0,
              toolbarHeight: 48,
            )
          : null,
      body: SafeArea(
        top: !canGoBack,
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 28),
          children: [
            Semantics(
              header: true,
              child: Text(
                joined ? '내 기기' : '자녀 기기 연결',
                style: lettering(32, weight: FontWeight.w800, height: 1.2),
              ),
            ),
            const SizedBox(height: 16),
            _overview(stage),
            _ChildUploadFeedback(
              message: statusMessage,
              pending: rawError == null && sending,
              confirmed:
                  rawError == null &&
                  !sending &&
                  _uploadResult?.confirmed == true,
              failure: rawError != null,
            ),
            if (_uploadFailure case final failure?
                when !sending && !withdrawalPending)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: RecoveryNotice.forFailure(
                  failure,
                  title: '이용 기록을 보내지 못했어요',
                ),
              ),
            if (error case final failure?
                when androidRecoveryEnabled &&
                    (widget.connection.supportId == null || familyLoaded))
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: RecoveryNotice.forFailure(
                  IcareRequestFailure.from(failure),
                  title: stage == _ChildStage.signedOut
                      ? '로그인하지 못했어요'
                      : joined
                      ? '요청을 처리하지 못했어요'
                      : '가족을 연결하지 못했어요',
                ),
              ),
            if (stage != _ChildStage.restoring) ...[
              const SizedBox(height: 20),
              if (stage == _ChildStage.signedOut) ...[
                _accessForm(),
                const SizedBox(height: 18),
              ],
              if (stage == _ChildStage.needsFamily) _familyForm(),
              if (joined && familyLoaded) ...[
                _deviceState(context),
                const SizedBox(height: 18),
              ],
              if (stage != _ChildStage.needsFamily) _sharing(),
            ],
          ],
        ),
      ),
    );
  }
}

class _ChildUploadFeedback extends StatelessWidget {
  const _ChildUploadFeedback({
    required this.message,
    required this.pending,
    required this.confirmed,
    required this.failure,
  });

  final String? message;
  final bool pending, confirmed, failure;

  @override
  Widget build(BuildContext context) {
    final label = message;
    if (label == null) return const SizedBox.shrink();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final indicator = pending
        ? reduceMotion
              ? Icon(
                  Icons.schedule_rounded,
                  size: 18,
                  color: Palette.of(context).forest,
                )
              : SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Palette.of(context).forest,
                  ),
                )
        : confirmed
        ? Icon(
            Icons.check_circle_rounded,
            size: 18,
            color: Palette.of(context).forest,
          )
        : null;
    final feedback = Row(
      key: ValueKey((label, pending, confirmed, failure)),
      children: [
        if (indicator != null) ...[
          ExcludeSemantics(child: indicator),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: Text(
            label,
            style: lettering(
              14,
              color: failure
                  ? Theme.of(context).colorScheme.error
                  : confirmed
                  ? Palette.of(context).forest
                  : Palette.of(context).muted,
            ),
          ),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
      child: Semantics(
        liveRegion: true,
        child: reduceMotion
            ? feedback
            : AnimatedSwitcher(
                duration: const Duration(milliseconds: 160),
                reverseDuration: const Duration(milliseconds: 100),
                switchInCurve: Curves.easeOutCubic,
                layoutBuilder: (current, previous) => Stack(
                  alignment: AlignmentDirectional.topStart,
                  children: [
                    for (final child in previous)
                      ExcludeSemantics(child: child),
                    ?current,
                  ],
                ),
                child: feedback,
              ),
      ),
    );
  }
}

class _ChildOverview extends StatelessWidget {
  const _ChildOverview({required this.stage, this.action});

  final _ChildStage stage;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final warm = stage == _ChildStage.withdrawing;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: warm
            ? Palette.of(context).conversationPaper
            : Palette.of(context).mint,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedSwitcher(
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              reverseDuration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 120),
              layoutBuilder: (current, previous) => Stack(
                alignment: AlignmentDirectional.topStart,
                children: [
                  for (final child in previous) ExcludeSemantics(child: child),
                  ?current,
                ],
              ),
              child: Row(
                key: ValueKey(stage),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(
                      stage.icon,
                      size: 24,
                      color: warm
                          ? Palette.of(context).conversationInk
                          : Palette.of(context).forest,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            stage.title,
                            style: lettering(
                              20,
                              weight: FontWeight.w800,
                              height: 1.3,
                            ),
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          stage.description,
                          style: lettering(
                            14,
                            color: Palette.of(context).muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (stage == _ChildStage.restoring) ...[
              const SizedBox(height: 14),
              const LinearProgressIndicator(semanticsLabel: '가족 상태 확인 중'),
            ],
            if (action case final button?) ...[
              const SizedBox(height: 14),
              button,
            ],
          ],
        ),
      ),
    );
  }
}

class _ChildSection extends StatelessWidget {
  const _ChildSection({required this.children, this.title, this.footer});

  final String? title;
  final List<Widget> children;
  final String? footer;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (title case final heading?)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 7),
          child: Semantics(
            header: true,
            child: Text(heading, style: lettering(15, weight: FontWeight.w700)),
          ),
        ),
      Material(
        color: Palette.of(context).white,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
      if (footer case final text?)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 7, 4, 0),
          child: Text(
            text,
            style: lettering(13, color: Palette.of(context).muted),
          ),
        ),
    ],
  );
}

class _ChildDivider extends StatelessWidget {
  const _ChildDivider();

  @override
  Widget build(BuildContext context) => Divider(
    height: 1,
    thickness: 1,
    indent: 16,
    endIndent: 16,
    color: Palette.of(context).line,
  );
}

class _ChildStatusRow extends StatelessWidget {
  const _ChildStatusRow(this.label, this.value);

  final String label, value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
    child: Semantics(
      label: '$label, $value',
      excludeSemantics: true,
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: lettering(14, weight: FontWeight.w600)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: lettering(14, color: Palette.of(context).muted),
            ),
          ),
        ],
      ),
    ),
  );
}
