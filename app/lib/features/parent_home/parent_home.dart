import 'dart:async';

import 'package:flutter/foundation.dart'
    show kDebugMode, kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../child/child_connection_page.dart';
import 'account_settings_page.dart';
import 'session_store.dart';

import 'design.dart';
import 'community_connection.dart';
import 'community_post_page.dart';
import 'home_designs.dart';
import 'family_insights.dart';
import 'parent_tab_bar.dart';
import 'recovery_notice.dart';
import 'request_failure.dart';
import 'usage_calendar.dart';
import 'usage_day.dart';

class ParentHome extends StatefulWidget {
  const ParentHome({
    super.key,
    this.designPreview = false,
    this.connection,
    this.disposeConnection = true,
  });
  final bool designPreview;
  final CommunityConnection? connection;
  final bool disposeConnection;

  static String get serviceApiBase => _ParentHomeState.apiBase;
  @override
  State<ParentHome> createState() => _ParentHomeState();
}

class _ParentHomeState extends State<ParentHome>
    with SingleTickerProviderStateMixin {
  int tab = 0;
  late final tabTransition = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
    value: 1,
  );
  late final tabOpacity = tabTransition
      .drive(CurveTween(curve: Curves.easeOutCubic))
      .drive(Tween(begin: .82, end: 1.0));
  static const _configuredApiBase = String.fromEnvironment(
    'ICARE_API_BASE_URL',
    defaultValue: kIsWeb ? '/' : (kDebugMode ? 'http://127.0.0.1:8811' : ''),
  );
  static bool get _isIOS =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  static String get apiBase {
    if (!_isIOS || kDebugMode) return _configuredApiBase;
    final uri = Uri.tryParse(_configuredApiBase);
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty
        ? _configuredApiBase
        : '';
  }

  String? selectedChild;
  late final CommunityConnection? community;

  @override
  void initState() {
    super.initState();
    final base = apiBase;
    community =
        widget.connection ??
        (widget.designPreview || base.isEmpty
            ? null
            : CommunityConnection(
                base,
                sessionStore:
                    _isIOS ||
                        (!kIsWeb &&
                            defaultTargetPlatform == TargetPlatform.android)
                    ? SecureSessionStore('$base#parent')
                    : null,
              ));
    community?.addListener(accountChanged);
    if (community != null) unawaited(community!.restore());
  }

  void accountChanged() => setState(() {
    if (community?.supportId == null) selectedChild = null;
  });

  Widget insights(int index, CommunityConnection connection) => FamilyInsights(
    connection: connection,
    supportId: connection.supportId,
    analysis: index == 1,
    visible: tab == index,
    childId: selectedChild,
    selectChild: (id) => setState(() => selectedChild = id),
    openAccount: () => selectTab(3),
    openAnalysis: () => selectTab(1),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) tabTransition.value = 1;
  }

  void selectTab(int value) {
    if (value == tab) return;
    setState(() => tab = value);
    HapticFeedback.selectionClick();
    if (!MediaQuery.disableAnimationsOf(context)) {
      tabTransition.forward(from: 0);
    }
  }

  @override
  void dispose() {
    community?.removeListener(accountChanged);
    if (widget.connection == null || widget.disposeConnection) {
      community?.dispose();
    }
    tabTransition.dispose();
    super.dispose();
  }

  void showPanel(String title, List<Widget> content) {
    showModalBottomSheet<void>(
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
      builder: (context) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .79,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(23, 0, 23, 24),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: lettering(24, weight: FontWeight.w800),
                    ),
                  ),
                  IconButton(
                    tooltip: '닫기',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ...content,
            ],
          ),
        ),
      ),
    );
  }

  void showTopic(Topic topic) {
    final evidence = topic == Topic.game
        ? '어제 ${topic.yesterday}분, 오늘 ${topic.today}분. 이틀 모두 같은 게임을 이용했어요.'
        : 'YouTube를 오늘 ${topic.today}분 이용했어요. 확인할 수 있는 범위는 앱 이용시간까지예요.';
    showPanel(topic.title, [
      detail('추천 근거', evidence),
      if (topic != Topic.game) detail('오늘 건넬 질문', topic.question),
      detail('함께할 활동', topic.activity),
    ]);
  }

  Widget detail(String title, String body) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 5),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: lettering(
            15,
            weight: FontWeight.w700,
            color: Palette.of(context).brand,
          ),
        ),
        const SizedBox(height: 4),
        Text(body, style: lettering(16)),
      ],
    ),
  );

  Widget secondaryTab(BuildContext context, int index) {
    final connection = community;
    if (connection != null) {
      if (index == 1) return insights(index, connection);
      if (index == 2) {
        return ConnectedCommunity(
          connection: connection,
          supportId: connection.supportId,
          visible: tab == 2,
          openAccount: () => selectTab(3),
        );
      }
      if (index == 3) {
        return ParentAccount(
          connection: connection,
          openChild: () {
            final child = CommunityConnection(
              apiBase,
              role: 'child',
              sessionStore:
                  !kIsWeb && defaultTargetPlatform == TargetPlatform.android
                  ? SecureSessionStore('$apiBase#child')
                  : null,
            );
            Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => ChildConnectionPage(
                  connection: child,
                  disposeConnection: true,
                ),
              ),
            );
          },
        );
      }
    }
    final title = ParentTabBar.tabs[index].label!;
    return ListView(
      primary: false,
      padding: EdgeInsets.fromLTRB(
        20,
        4,
        20,
        24 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        IcareScreenHeading(title),
        const SizedBox(height: 4),
        Text(
          index == 1 ? '예시 데이터 · $refreshedAt' : '예시 데이터',
          style: lettering(13, color: Palette.of(context).muted),
        ),
        const SizedBox(height: 18),
        if (index == 1) ...[
          RecordsPanel(
            onOpen: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => UsageCalendarPage(
                  days: demoUsageDays,
                  through: demoUsageThrough,
                  sourceLabel: '예시 데이터',
                ),
              ),
            ),
          ),
        ],
        if (index == 2) ...[
          CommunityListRow(
            title: CommunityPostPage.exampleTitle,
            byline: '마인크래프트',
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => const CommunityPostPage.example(),
              ),
            ),
          ),
        ],
        if (index == 3) ...[
          detail('가족', '하린 · 부모 화면 예시'),
          detail('화면에 쓰인 기록', '화면에 표시한 이용시간과 관심사는 예시 데이터예요.'),
          const AccountSettingsEntry(),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.designPreview && community == null) {
      if (!androidRecoveryEnabled) {
        return const Scaffold(
          body: SafeArea(
            child: Center(child: Text('앱의 API 서버 주소가 설정되지 않았어요.')),
          ),
        );
      }
      return Scaffold(
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: const [
              RecoveryNotice(
                kind: RecoveryKind.unexpected,
                title: '아이케어를 열 수 없어요',
                message: '관리자에게 앱의 연결 설정을 확인해 달라고 요청해 주세요.',
              ),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      extendBody: true,
      body: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: FadeTransition(
            opacity: tabOpacity,
            child: IndexedStack(
              index: tab,
              children: [
                if (community case final connection?)
                  insights(0, connection)
                else
                  HomeBody(onTopic: showTopic),
                for (var i = 1; i < ParentTabBar.tabs.length; i++)
                  Builder(builder: (context) => secondaryTab(context, i)),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: ParentTabBar(
        selectedIndex: tab,
        onSelected: selectTab,
      ),
    );
  }
}
