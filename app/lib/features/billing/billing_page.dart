import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../parent_home/design.dart';
import 'billing_data.dart';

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
      final error = widget.data.subscriptionError;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Material(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: Palette.line),
            ),
            color: Palette.white,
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
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (current == null) ...[
                            Text(
                              'I-CARE PASS',
                              style: lettering(18, weight: FontWeight.w700),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              error ?? '이용권을 확인하고 있어요.',
                              style: lettering(14, color: Palette.muted),
                            ),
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
                              style: lettering(14, color: Palette.muted),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: Palette.muted,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (error != null)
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
  BillingPlanId? _selected;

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
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_changeLabel(plan.id)),
        content: Text(
          '${plan.displayName} · ${_price(plan.monthlyPriceKrw)}\n'
          '가상 구독 변경이며 실제 결제가 발생하지 않아요.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('변경 확인'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted && _sameSession) {
      await data.change(plan.id);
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
      final selected = _selected ?? data.pendingTarget ?? active;
      final plan = catalog?.plans
          .where((plan) => plan.id == selected)
          .firstOrNull;
      final error = data.subscriptionError ?? data.catalogError;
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
                  color: Palette.muted,
                  weight: FontWeight.w700,
                ),
              ),
              if (error != null || data.changeError != null) ...[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (error != null) Text(error),
                      if (data.changeError case final changeError?)
                        Text(changeError),
                      if (pending != null)
                        Text('${pending.label} 변경 요청의 결과를 다시 확인할 수 있어요.'),
                    ],
                  ),
                ),
                Wrap(
                  children: [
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
                            : data.retryPending,
                        child: const Text('변경 요청 다시 확인'),
                      ),
                  ],
                ),
              ],
              if (catalog == null && error == null) ...[
                const SizedBox(height: 30),
                const Center(child: CircularProgressIndicator()),
              ],
              if (catalog != null) ...[
                const SizedBox(height: 15),
                for (final item in catalog.plans) ...[
                  _PlanCard(
                    plan: item,
                    current: active == item.id,
                    selected: selected == item.id,
                    availableBenefits: catalog.availableBenefits,
                    onSelect: data.changing
                        ? null
                        : () => setState(() => _selected = item.id),
                  ),
                  const SizedBox(height: 10),
                ],
                const SizedBox(height: 8),
                Text(
                  '모든 이용권에 포함',
                  style: lettering(15, weight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  '사용 기록 조회와 목표 설정, 기본 관심사 TOP 5, '
                  '기본 대화·활동 추천, 학부모 커뮤니티',
                  style: lettering(14, color: Palette.muted),
                ),
                const SizedBox(height: 8),
                Text(
                  '구독 배지는 이용권 등급을 표시해요.',
                  style: lettering(13, color: Palette.muted),
                ),
              ],
            ],
          ),
        ),
        bottomNavigationBar: catalog == null
            ? null
            : SafeArea(
                minimum: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: FilledButton(
                  onPressed: plan == null || !data.canChange(plan.id)
                      ? null
                      : () => _confirm(plan),
                  child: Text(
                    data.changing
                        ? '이용권 변경 중…'
                        : plan == null
                        ? '이용권 변경'
                        : active == plan.id
                        ? '현재 이용 중'
                        : _changeLabel(plan.id),
                  ),
                ),
              ),
      );
    },
  );
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.plan,
    required this.current,
    required this.selected,
    required this.availableBenefits,
    required this.onSelect,
  });

  final BillingPlan plan;
  final bool current, selected;
  final Set<BillingBenefit> availableBenefits;
  final VoidCallback? onSelect;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: Material(
      color: Palette.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected ? Palette.forest : Palette.line,
          width: selected ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onSelect,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (plan.badge case final badge?)
                          BillingPlanBadge(badge, label: plan.displayName)
                        else
                          Text(
                            plan.displayName,
                            style: lettering(19, weight: FontWeight.w800),
                          ),
                        if (current)
                          Text(
                            '이용 중',
                            style: lettering(
                              13,
                              color: Palette.forest,
                              weight: FontWeight.w700,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    selected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    color: selected ? Palette.forest : Palette.muted,
                    size: 20,
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                _price(plan.monthlyPriceKrw),
                style: lettering(17, weight: FontWeight.w700),
              ),
              if (plan.benefits.isNotEmpty) const SizedBox(height: 6),
              for (final item in plan.benefits)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    availableBenefits.contains(item)
                        ? item.label
                        : '${item.label} · 제공 예정',
                    style: lettering(14, color: Palette.muted),
                  ),
                ),
            ],
          ),
        ),
      ),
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
    final (background, ink) = id == BillingPlanId.blue
        ? (const Color(0xFFE3EEF7), const Color(0xFF254A69))
        : (Palette.conversationPaper, const Color(0xFF69491D));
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
