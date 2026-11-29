import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../platform/activity_batch.dart';
import '../../platform/activity_collector.dart';
import '../../platform/device_bridge.dart';
import '../parent_home/community_connection.dart';
import '../parent_home/recovery_notice.dart';
import '../parent_home/request_failure.dart';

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

  @override
  State<ChildConnectionPage> createState() => _ChildConnectionPageState();
}

class _ChildConnectionPageState extends State<ChildConnectionPage>
    with WidgetsBindingObserver {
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
  int uploadGeneration = 0;
  String? uploadMessage;
  IcareRequestFailure? uploadFailure;
  String? revocationKey;
  bool withdrawalPending = false;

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

  Future<void> _restore({bool retry = false}) async {
    if (retry) setState(() => restoring = true);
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
      if (mounted) setState(() => restoring = false);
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
    uploadMessage = null;
    uploadFailure = null;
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
        setState(() => uploadMessage = '설정을 열 수 없어요. 기기 설정에서 사용정보 접근을 허용하세요.');
      }
    } on PlatformException {
      if (mounted) setState(() => uploadMessage = '기기의 사용정보 접근 설정을 열 수 없어요.');
    }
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
      uploadMessage = null;
      uploadFailure = null;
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
        uploadMessage = sent > 0
            ? '이용 기록을 보냈어요.'
            : retried > 0
            ? '전송을 기다리던 이용 기록을 보냈어요.'
            : '보낼 수 있는 이용 기록이 아직 없어요.';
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
          uploadFailure = IcareRequestFailure(
            message,
            kind: e.code == 'UPLOAD_FAILED'
                ? RecoveryKind.unexpected
                : RecoveryKind.informational,
          );
        } else {
          uploadMessage = message;
        }
        if (e.code == 'WITHDRAWAL_PENDING') withdrawalPending = true;
        if (e.code == 'PERMISSION_REQUIRED' || e.code == 'PERMISSION_REVOKED') {
          await _refreshCapabilities();
        }
      }
    } catch (error) {
      if (current()) {
        if (androidRecoveryEnabled) {
          uploadFailure = IcareRequestFailure.from(error);
        } else {
          uploadMessage = '이용 기록을 보내지 못했어요. 다시 시도하세요.';
        }
      }
    } finally {
      if (current()) setState(() => sending = false);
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
      if (mounted) setState(() => busy = false);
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

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('자녀 기기 연결')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        if (restoring &&
            (!androidRecoveryEnabled ||
                widget.connection.restoreFailure == null))
          const Center(child: CircularProgressIndicator())
        else if (widget.connection.supportId == null) ...[
          if (widget.connection.restoreFailure case final failure?
              when androidRecoveryEnabled) ...[
            RecoveryNotice.forFailure(
              failure,
              title: '연결된 계정을 확인하지 못했어요',
              onRetry: busy ? null : () => _restore(retry: true),
            ),
            const SizedBox(height: 16),
          ],
          const Text('자녀 테스트 계정으로 접속해 주세요.'),
          TextField(
            controller: accessCode,
            obscureText: true,
            decoration: const InputDecoration(labelText: '테스트 접속 코드'),
          ),
          FilledButton(
            onPressed: busy || restoring
                ? null
                : () => _perform(() async {
                    await widget.connection.signIn(accessCode.text.trim());
                    accessCode.clear();
                    await _loadFamily();
                  }),
            child: const Text('접속'),
          ),
        ] else if (!familyLoaded) ...[
          if (androidRecoveryEnabled)
            RecoveryNotice.forFailure(
              IcareRequestFailure.from(error ?? IcareRequestFailure.unexpected),
              title: '가족 연결 상태를 확인하지 못했어요',
              onRetry: () => _perform(_loadFamily, keepFailure: true),
              retryLabel: '가족 상태 다시 확인',
              retryingLabel: '가족 상태 확인 중…',
            )
          else ...[
            const Text('가족 연결 상태를 확인하지 못했어요.'),
            OutlinedButton(
              onPressed: busy ? null : () => _perform(_loadFamily),
              child: const Text('가족 상태 다시 확인'),
            ),
          ],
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
            subtitle: const Text(
              '사용한 앱의 이름, 분류, 사용시간과 날짜를 가족에게 공유해요. 대화 내용이나 입력한 글은 수집하지 않아요.',
            ),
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
          if (withdrawalPending) ...[
            const Text('수집이 중지되었어요. 서버에 동의 철회 요청을 보내야 해요.'),
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () => _perform(() => _sendWithdrawal(begin: false)),
              child: const Text('동의 철회 요청 다시 보내기'),
            ),
          ] else if (consent) ...[
            if (supportsUsage) ...[
              const Text('최근 7일 동안 기기에서 확인된 앱 이용 통계를 보낼 수 있어요.'),
              if (!usageAccess)
                OutlinedButton(
                  onPressed: busy ? null : _openUsageSettings,
                  child: const Text('사용정보 접근 설정'),
                )
              else
                FilledButton(
                  onPressed: busy || sending ? null : _sendUsage,
                  child: Text(sending ? '이용 기록 보내는 중…' : '이용 기록 보내기'),
                ),
              if (uploadMessage != null) Text(uploadMessage!),
              if (uploadFailure case final failure?)
                RecoveryNotice.forFailure(failure, title: '이용 기록을 보내지 못했어요'),
            ] else if (bridge.isAndroid)
              const Text('기기에서 사용정보 조회 상태를 확인할 수 없어요.')
            else
              const Text('앱 이용 기록 전송은 Android 기기에서 지원해요.'),
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () => _perform(() => _changeConsent(false)),
              child: const Text('수집 동의 철회'),
            ),
          ] else ...[
            const Text('수집 동의를 철회했어요.'),
            const Text('다시 동의하면 앱별 사용시간과 날짜를 수집할 수 있어요.'),
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () => _perform(() => _changeConsent(true)),
              child: const Text('수집 동의 다시 설정'),
            ),
          ],
        ],
        if (error case final failure?)
          if (!androidRecoveryEnabled)
            Text(failure.toString())
          else if (widget.connection.supportId == null || familyLoaded)
            RecoveryNotice.forFailure(
              IcareRequestFailure.from(failure),
              title: widget.connection.supportId == null
                  ? '로그인하지 못했어요'
                  : joined
                  ? '요청을 처리하지 못했어요'
                  : '가족을 연결하지 못했어요',
            ),
      ],
    ),
  );
}
