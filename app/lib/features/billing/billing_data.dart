import 'package:flutter/foundation.dart';

import '../parent_home/request_failure.dart';

typedef BillingRequest = Future<Map<String, dynamic>> Function(
  String path, {
  Map<String, dynamic>? body,
  String? requestKey,
});

enum BillingPlanId {
  basic,
  blue,
  gold;

  String get label => name.toUpperCase();

  static BillingPlanId? parsePaidBadge(Object? value) => switch (value) {
    'blue' => blue,
    'gold' => gold,
    _ => null,
  };
}

enum BillingBenefit {
  badge('subscription_badge', 'subscriptionBadge', '구독 등급 배지'),
  detailedInterests('detailed_interests', 'detailedInterests', '상세 관심사 분석'),
  weeklyReport('weekly_report', 'weeklyReport', '주간 리포트와 관심사 변화'),
  recommendations(
    'enhanced_recommendations',
    'enhancedRecommendations',
    '상세 대화·활동 추천',
  ),
  monthlyReport('monthly_report', 'monthlyReport', '상세 월간 리포트'),
  multiChildAnalysis('multi_child_analysis', 'multiChildAnalysis', '다자녀 심층 분석');

  const BillingBenefit(this.code, this.entitlementKey, this.label);
  final String code, entitlementKey, label;

  static Set<BillingBenefit> fromCodes(Object? codes) {
    final names = (codes as List).cast<String>().toSet();
    return Set.unmodifiable(
      values.where((benefit) => names.contains(benefit.code)),
    );
  }
}

class BillingPlan {
  BillingPlan._(Map<String, dynamic> json)
    : id = BillingPlanId.values.byName(json['planId'] as String),
      displayName = json['displayName'] as String,
      monthlyPriceKrw = _monthlyPrice(json),
      badge = BillingPlanId.parsePaidBadge(json['badge']),
      benefits = BillingBenefit.fromCodes(json['benefits']);

  final BillingPlanId id;
  final String displayName;
  final int monthlyPriceKrw;
  final BillingPlanId? badge;
  final Set<BillingBenefit> benefits;
}

class BillingCatalog {
  BillingCatalog.fromJson(Map<String, dynamic> json)
    : plans = List.unmodifiable(
        (json['plans'] as List).cast<Map<String, dynamic>>().map(BillingPlan._),
      ),
      availableBenefits = BillingBenefit.fromCodes(json['availableBenefits']) {
    if (json['billingMode'] != 'simulated' ||
        json['currency'] != 'KRW' ||
        plans.length != BillingPlanId.values.length ||
        plans.map((plan) => plan.id).toSet().length != plans.length) {
      throw const FormatException('Invalid billing catalog');
    }
  }

  final List<BillingPlan> plans;
  final Set<BillingBenefit> availableBenefits;
}

class BillingSubscription {
  BillingSubscription.fromJson(Map<String, dynamic> json)
    : id = BillingPlanId.values.byName(json['planId'] as String),
      monthlyPriceKrw = _monthlyPrice(json),
      badge = BillingPlanId.parsePaidBadge(json['badge']),
      availableBenefits = BillingBenefit.fromCodes(json['availableBenefits']),
      entitlements = Set.unmodifiable(
        BillingBenefit.values.where(
          (benefit) =>
              (json['entitlements'] as Map)[benefit.entitlementKey] == true,
        ),
      ) {
    if (json['billingMode'] != 'simulated' || json['status'] != 'active') {
      throw const FormatException('Invalid subscription');
    }
  }

  final BillingPlanId id;
  final int monthlyPriceKrw;
  final BillingPlanId? badge;
  final Set<BillingBenefit> availableBenefits, entitlements;

  BillingPlanId? get visibleBadge =>
      availableBenefits.contains(BillingBenefit.badge) &&
          entitlements.contains(BillingBenefit.badge)
      ? badge
      : null;
}

int _monthlyPrice(Map<String, dynamic> json) {
  final value = json['monthlyPriceKrw'] as int;
  if (value < 0) throw const FormatException('Negative monthly price');
  return value;
}

class BillingRequestFailure extends IcareRequestFailure {
  const BillingRequestFailure(super.message, int? statusCode, {super.kind})
    : super(statusCode: statusCode);

  bool get definitelyRejected =>
      const {400, 401, 403, 404, 409, 429}.contains(statusCode);
}

class BillingData extends ChangeNotifier {
  BillingData(this._request, this._newKey);

  final BillingRequest _request;
  final String Function() _newKey;
  final _changeKeys = <BillingPlanId, String>{};
  bool _disposed = false;
  String? _account;
  int _sessionVersion = 0;
  BillingCatalog? _catalog;
  BillingSubscription? _subscription;
  BillingPlanId? _pendingTarget;
  bool _loadingCatalog = false, _loadingSubscription = false, _changing = false;
  IcareRequestFailure? _catalogFailure, _subscriptionFailure;
  String? _changeError;

  int get sessionVersion => _sessionVersion;
  bool get connected => !_disposed && _account != null;
  BillingCatalog? get catalog => _catalog;
  BillingSubscription? get subscription => _subscription;
  BillingPlanId? get pendingTarget => _pendingTarget;
  bool get loadingCatalog => _loadingCatalog;
  bool get loadingSubscription => _loadingSubscription;
  bool get changing => _changing;
  IcareRequestFailure? get catalogFailure => _catalogFailure;
  IcareRequestFailure? get subscriptionFailure => _subscriptionFailure;
  String? get catalogError => _catalogFailure?.message;
  String? get subscriptionError => _subscriptionFailure?.message;
  String? get changeError => _changeError;

  void setSession(String? account, {Object? subscription}) {
    _sessionVersion++;
    _account = account;
    _catalog = null;
    _subscription = account == null ? null : _parseOptional(subscription);
    _pendingTarget = null;
    _changeKeys.clear();
    _catalogFailure = _subscriptionFailure = null;
    _changeError = null;
    _loadingCatalog = _loadingSubscription = _changing = false;
    notifyListeners();
  }

  void seedSubscription(int version, Object? subscription) {
    if (!_owns(version) || _subscription != null || _loadingSubscription) {
      return;
    }
    if (_parseOptional(subscription) case final current?) {
      _subscription = current;
      _subscriptionFailure = null;
      notifyListeners();
    }
  }

  BillingSubscription? _parseOptional(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    try {
      return BillingSubscription.fromJson(value);
    } catch (_) {
      return null;
    }
  }

  bool _owns(int version) => connected && version == _sessionVersion;

  String _message(Object error, String fallback) =>
      error is BillingRequestFailure ? error.message : fallback;

  IcareRequestFailure _readFailure(Object error, String legacyFallback) =>
      androidRecoveryEnabled
      ? IcareRequestFailure.from(error)
      : IcareRequestFailure(_message(error, legacyFallback));

  Future<void> refreshCatalog() async {
    if (!connected || _loadingCatalog) return;
    final version = _sessionVersion;
    _loadingCatalog = true;
    if (!androidRecoveryEnabled) _catalogFailure = null;
    notifyListeners();
    try {
      if (!_owns(version)) return;
      final next = BillingCatalog.fromJson(await _request('billing/plans'));
      if (_owns(version)) {
        _catalog = next;
        _catalogFailure = null;
      }
    } catch (error) {
      if (_owns(version)) {
        _catalogFailure = _readFailure(error, '이용권 상품을 읽을 수 없어요.');
      }
    } finally {
      if (_owns(version)) {
        _loadingCatalog = false;
        notifyListeners();
      }
    }
  }

  Future<void> refreshSubscription() async {
    if (!connected || _loadingSubscription || _changing) return;
    final version = _sessionVersion;
    _loadingSubscription = true;
    if (!androidRecoveryEnabled) _subscriptionFailure = null;
    notifyListeners();
    try {
      if (!_owns(version)) return;
      final next = BillingSubscription.fromJson(
        await _request('me/subscription'),
      );
      if (_owns(version)) {
        _subscription = next;
        _subscriptionFailure = null;
      }
    } catch (error) {
      if (_owns(version)) {
        _subscriptionFailure = _readFailure(error, '현재 이용권을 확인할 수 없어요.');
      }
    } finally {
      if (_owns(version)) {
        _loadingSubscription = false;
        notifyListeners();
      }
    }
  }

  Future<void> refreshPass() async {
    await Future.wait([refreshSubscription(), refreshCatalog()]);
  }

  bool canChange(BillingPlanId target) =>
      _canSubmit(target) && _subscription?.id != target;

  bool _canSubmit(BillingPlanId target) =>
      connected &&
      !_changing &&
      !_loadingSubscription &&
      _subscription != null &&
      _catalog != null &&
      (_pendingTarget == null || _pendingTarget == target);

  Future<void> change(BillingPlanId target) async {
    if (canChange(target)) await _submit(target);
  }

  Future<void> retryPending() async {
    if (_pendingTarget case final target? when _canSubmit(target)) {
      await _submit(target);
    }
  }

  Future<void> _submit(BillingPlanId target) async {
    final version = _sessionVersion;
    final key = _changeKeys.putIfAbsent(target, _newKey);
    _changing = true;
    _changeError = null;
    notifyListeners();
    try {
      if (!_owns(version)) return;
      final response = target == BillingPlanId.basic
          ? await _request('billing/cancel', body: {}, requestKey: key)
          : await _request(
              'billing/demo-checkout',
              body: {'planId': target.name},
              requestKey: key,
            );
      final next = BillingSubscription.fromJson(response);
      if (_owns(version)) {
        _pendingTarget = null;
        _changeKeys.remove(target);
        _subscription = next;
        _subscriptionFailure = null;
      }
    } catch (error) {
      if (_owns(version)) {
        if (error is BillingRequestFailure && error.definitelyRejected) {
          _pendingTarget = null;
          _changeKeys.remove(target);
        } else {
          _pendingTarget = target;
        }
        _changeError = _message(error, '변경 결과를 확인하지 못했어요.');
      }
    } finally {
      if (_owns(version)) {
        _changing = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
