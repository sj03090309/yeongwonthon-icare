import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../parent_home/design.dart';
import '../parent_home/recovery_notice.dart';
import '../parent_home/request_failure.dart';
import 'billing_data.dart';
import 'plan_switch.dart';

class BillingAccountCard extends StatefulWidget {
  const BillingAccountCard({super.key, required this.data});
  final BillingData data;

  @override
  State<BillingAccountCard> createState() => _BillingAccountCardState();
}

class _BillingAccountCardState extends State<BillingAccountCard> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.data.subscription == null) {
        unawaited(widget.data.refreshSubscription());
      }
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.data,
    builder: (context, _) {
      if (!widget.data.connected) return const SizedBox.shrink();
      final current = widget.data.subscription;
      final failure = widget.data.subscriptionFailure;
      final recoveryFailure = androidRecoveryEnabled ? failure : null;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Material(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: Palette.of(context).line),
            ),
            color: Palette.of(context).white,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => BillingPage(data: widget.data),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(15),
                child: Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (current == null) ...[
                            Text(
                              'I-CARE PASS',
                              style: lettering(18, weight: FontWeight.w700),
                            ),
                            if (recoveryFailure == null) ...[
                              const SizedBox(height: 3),
                              Text(
                                widget.data.subscriptionError ??
                                    '이용권을 확인하고 있어요.',
                                style: lettering(
                                  14,
                                  color: Palette.of(context).muted,
                                ),
                              ),
                            ],
                          ] else ...[
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  '${current.id.label} 이용권',
                                  style: lettering(18, weight: FontWeight.w700),
                                ),
                                if (current.visibleBadge case final badge?)
                                  BillingPlanBadge(badge),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${_price(current.monthlyPriceKrw)} · 가상 구독',
                              style: lettering(
                                14,
                                color: Palette.of(context).muted,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        '플랜 비교',
                        textAlign: TextAlign.end,
                        style: lettering(
                          13,
                          color: Palette.of(context).forest,
                          weight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: Palette.of(context).forest,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (recoveryFailure != null) ...[
            const SizedBox(height: 10),
            RecoveryNotice.forFailure(
              recoveryFailure,
              title: '현재 이용권을 확인하지 못했어요',
              previousContent: current == null
                  ? null
                  : '마지막으로 확인한 이용권을 표시하고 있어요.',
              onRetry: widget.data.refreshSubscription,
              retryLabel: '이용권 다시 조회',
              retryingLabel: '이용권 조회 중…',
            ),
          ] else if (failure != null)
            TextButton(
              onPressed: widget.data.loadingSubscription
                  ? null
                  : widget.data.refreshSubscription,
              child: const Text('이용권 다시 조회'),
            ),
        ],
      );
    },
  );
}

class BillingPage extends StatefulWidget {
  const BillingPage({super.key, required this.data});
  final BillingData data;

  @override
  State<BillingPage> createState() => _BillingPageState();
}

class _BillingPageState extends State<BillingPage> {
  BillingData get data => widget.data;
  late final int _version;
  BillingPlanId? _selected, _changedTo;

  bool get _sameSession => data.connected && data.sessionVersion == _version;

  @override
  void initState() {
    super.initState();
    _version = data.sessionVersion;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _sameSession) unawaited(data.refreshPass());
    });
  }

  String _changeLabel(BillingPlanId id) =>
      id == BillingPlanId.basic ? 'BASIC으로 변경' : '${id.label} PASS 체험하기';

  Future<void> _confirm(BillingPlan plan) async {
    final from = data.subscription?.id;
    if (from == null || !_sameSession || !data.canChange(plan.id)) return;
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Palette.of(context).white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : const AnimationStyle(
              duration: Duration(milliseconds: 280),
              reverseDuration: Duration(milliseconds: 210),
            ),
      builder: (sheetContext) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: ListenableBuilder(
            listenable: data,
            builder: (context, _) {
              final canConfirm =
                  _sameSession &&
                  data.subscription?.id == from &&
                  data.canChange(plan.id);
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '이용권 변경 확인',
                    style: lettering(23, weight: FontWeight.w800),
                  ),
                  const SizedBox(height: 16),
                  _CheckoutRow(label: '현재 이용권', value: from.label),
                  _CheckoutRow(label: '변경할 이용권', value: plan.displayName),
                  _CheckoutRow(
                    label: '플랜 표시 가격',
                    value: _price(plan.monthlyPriceKrw),
                  ),
                  Divider(height: 24, color: Palette.of(context).line),
                  const _CheckoutRow(
                    label: '실제 청구 금액',
                    value: '0원',
                    emphasized: true,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    canConfirm
                        ? '가상 구독으로 실제 결제가 발생하지 않아요.'
                        : '이용권 상태가 바뀌었어요. 플랜을 다시 확인해 주세요.',
                    style: lettering(14, color: Palette.of(context).muted),
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: canConfirm
                        ? () => Navigator.of(sheetContext).pop(true)
                        : null,
                    child: const Text('변경 확인'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(sheetContext).pop(),
                    child: const Text('취소'),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    if (confirmed != true ||
        !mounted ||
        !_sameSession ||
        data.subscription?.id != from ||
        !data.canChange(plan.id)) {
      return;
    }
    await _completePlanChange(plan.id, () => data.change(plan.id));
  }

  Future<void> _completePlanChange(
    BillingPlanId target,
    Future<void> Function() submit,
  ) async {
    await submit();
    if (mounted &&
        _sameSession &&
        data.subscription?.id == target &&
        data.pendingTarget == null &&
        data.changeError == null) {
      setState(() => _changedTo = target);
      final messenger = ScaffoldMessenger.of(context);
      messenger
        ..removeCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Row(
              children: [
                Icon(
                  Icons.check_circle_outline_rounded,
                  size: 20,
                  color: Theme.of(context).colorScheme.onInverseSurface,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    target == BillingPlanId.basic
                        ? 'BASIC 이용권으로 변경되었습니다.'
                        : '${target.label} 플랜 가입이 완료되었습니다.',
                  ),
                ),
              ],
            ),
          ),
          snackBarAnimationStyle: MediaQuery.disableAnimationsOf(context)
              ? AnimationStyle.noAnimation
              : const AnimationStyle(
                  duration: Duration(milliseconds: 230),
                  reverseDuration: Duration(milliseconds: 160),
                ),
        );
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) {
      if (!_sameSession) {
        return Scaffold(
          appBar: AppBar(title: const Text('I-CARE PASS')),
          body: const Center(child: Text('세션이 변경되었어요. 다시 로그인하세요.')),
        );
      }
      final catalog = data.catalog;
      final subscription = data.subscription;
      final active = subscription?.id;
      final selected =
          _selected ?? data.pendingTarget ?? active ?? BillingPlanId.basic;
      final plan = catalog?.plans.firstWhere((plan) => plan.id == selected);
      final subscriptionFailure = data.subscriptionFailure;
      final readFailure = subscriptionFailure ?? data.catalogFailure;
      final recoveryFailure = androidRecoveryEnabled ? readFailure : null;
      final legacyReadError = androidRecoveryEnabled
          ? null
          : data.subscriptionError ?? data.catalogError;
      final changeError = data.changeError;
      final loading = data.loadingCatalog || data.loadingSubscription;
      final pending = data.pendingTarget;

      return Scaffold(
        appBar: AppBar(title: const Text('I-CARE PASS')),
        body: SafeArea(
          top: false,
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            children: [
              Text(
                '가상 구독 · 실제 결제 없음',
                style: lettering(
                  14,
                  color: Palette.of(context).muted,
                  weight: FontWeight.w700,
                ),
              ),
              if (recoveryFailure != null) ...[
                const SizedBox(height: 12),
                RecoveryNotice.forFailure(
                  recoveryFailure,
                  title: subscriptionFailure != null
                      ? '현재 이용권을 확인하지 못했어요'
                      : '플랜을 불러오지 못했어요',
                  onRetry: data.changing ? null : data.refreshPass,
                  retryLabel: '다시 조회',
                  retryingLabel: '조회 중…',
                ),
              ],
              if (legacyReadError != null || changeError != null) ...[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (legacyReadError != null) Text(legacyReadError),
                      if (changeError != null) Text(changeError),
                      if (pending != null)
                        Text('${pending.label} 변경 요청의 결과를 다시 확인할 수 있어요.'),
                    ],
                  ),
                ),
                Wrap(
                  children: [
                    if (recoveryFailure == null)
                      TextButton(
                        onPressed: loading || data.changing
                            ? null
                            : data.refreshPass,
                        child: const Text('다시 조회'),
                      ),
                    if (pending != null)
                      TextButton(
                        onPressed: loading || data.changing
                            ? null
                            : () => _completePlanChange(
                                pending,
                                data.retryPending,
                              ),
                        child: const Text('변경 요청 다시 확인'),
                      ),
                  ],
                ),
              ],
              if (catalog == null && readFailure == null) ...[
                const SizedBox(height: 30),
                const Center(child: CircularProgressIndicator()),
              ],
              if (catalog != null && plan != null) ...[
                const SizedBox(height: 15),
                BillingPlanSwitch(
                  plans: catalog.plans,
                  selected: selected,
                  onSelected: data.changing
                      ? null
                      : (id) => setState(() {
                          _selected = id;
                          _changedTo = null;
                        }),
                ),
                const SizedBox(height: 12),
                _PlanDetails(
                  plan: plan,
                  current: active == plan.id,
                  availableBenefits: catalog.availableBenefits,
                ),
              ],
            ],
          ),
        ),
        bottomNavigationBar: catalog == null
            ? null
            : SafeArea(
                minimum: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: BillingPlanAction(
                  busy: data.changing,
                  complete: _changedTo == active && _changedTo == plan?.id,
                  label: plan == null
                      ? '이용권 변경'
                      : active == plan.id
                      ? '현재 이용 중'
                      : _changeLabel(plan.id),
                  onPressed: plan == null || !data.canChange(plan.id)
                      ? null
                      : () => _confirm(plan),
                ),
              ),
      );
    },
  );
}

class _PlanDetails extends StatelessWidget {
  const _PlanDetails({
    required this.plan,
    required this.current,
    required this.availableBenefits,
  });

  final BillingPlan plan;
  final bool current;
  final Set<BillingBenefit> availableBenefits;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Palette.of(context).white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: Palette.of(context).line),
    ),
    child: Padding(
      padding: const EdgeInsets.all(17),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                plan.displayName,
                style: lettering(19, weight: FontWeight.w800),
              ),
              if (current)
                Text(
                  '이용 중',
                  style: lettering(
                    13,
                    color: Palette.of(context).forest,
                    weight: FontWeight.w700,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          BillingRollingPrice(
            won: plan.monthlyPriceKrw,
            spokenPrice: _price(plan.monthlyPriceKrw),
          ),
          BillingRollingLine(
            label: plan.monthlyPriceKrw == 0 ? '무료 이용권' : '월 표시 가격 · 실제 청구 0원',
          ),
          Divider(height: 28, color: Palette.of(context).line),
          Text('모든 플랜에 포함', style: lettering(15, weight: FontWeight.w700)),
          const SizedBox(height: 3),
          Text(
            '사용 기록 조회와 목표 설정, 기본 관심사 TOP 5, '
            '기본 대화·활동 추천, 학부모 커뮤니티',
            style: lettering(14, color: Palette.of(context).muted),
          ),
          AnimatedSize(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topLeft,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (plan.benefits.isNotEmpty) ...[
                  Divider(height: 28, color: Palette.of(context).line),
                  Text(
                    '이 플랜에서 추가되는 혜택',
                    style: lettering(15, weight: FontWeight.w700),
                  ),
                ],
                for (final item in plan.benefits)
                  Padding(
                    padding: const EdgeInsets.only(top: 7),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Icon(
                            availableBenefits.contains(item)
                                ? Icons.check_rounded
                                : Icons.schedule_rounded,
                            color: availableBenefits.contains(item)
                                ? Palette.of(context).forest
                                : Palette.of(context).muted,
                            size: 17,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            availableBenefits.contains(item)
                                ? item.label
                                : '${item.label} · 제공 예정',
                            style: lettering(
                              14,
                              color: Palette.of(context).muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _CheckoutRow extends StatelessWidget {
  const _CheckoutRow({
    required this.label,
    required this.value,
    this.emphasized = false,
  });

  final String label, value;
  final bool emphasized;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            label,
            style: lettering(
              14,
              color: emphasized
                  ? Palette.of(context).ink
                  : Palette.of(context).muted,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: lettering(
              emphasized ? 18 : 14,
              color: emphasized
                  ? Palette.of(context).forest
                  : Palette.of(context).ink,
              weight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );
}

class BillingPlanBadge extends StatelessWidget {
  const BillingPlanBadge(this.id, {super.key, this.label})
    : assert(id != BillingPlanId.basic);
  final BillingPlanId id;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final colors = Palette.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (background, ink) = id == BillingPlanId.blue
        ? dark
              ? (const Color(0xFF22394B), const Color(0xFFB7D8EE))
              : (const Color(0xFFE3EEF7), const Color(0xFF254A69))
        : (
            colors.conversationPaper,
            dark ? colors.conversationInk : const Color(0xFF69491D),
          );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Text(
          label ?? id.label,
          semanticsLabel: '${id.label} 구독 등급',
          style: lettering(14, color: ink, weight: FontWeight.w800),
        ),
      ),
    );
  }
}

String _price(int won) => won == 0
    ? '무료'
    : '월 ${won.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',')}원';
