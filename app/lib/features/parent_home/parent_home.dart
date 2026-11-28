import 'package:material_ui/material_ui.dart';

import 'design.dart';
import 'community_connection.dart';
import 'home_designs.dart';
import 'parent_tab_bar.dart';

class ParentHome extends StatefulWidget {
  const ParentHome({super.key, required this.initialDesign});
  final HomeDesign initialDesign;
  @override
  State<ParentHome> createState() => _ParentHomeState();
}

class _ParentHomeState extends State<ParentHome> {
  late HomeDesign design = widget.initialDesign;
  int tab = 0;
  static const apiBase = String.fromEnvironment('ICARE_API_BASE_URL');
  late final CommunityConnection? community;

  @override
  void initState() {
    super.initState();
    community = apiBase.isEmpty
        ? null
        : (CommunityConnection(apiBase)..addListener(accountChanged));
  }

  void accountChanged() => setState(() {});

  @override
  void dispose() {
    community?.removeListener(accountChanged);
    community?.dispose();
    super.dispose();
  }

  void showPanel(String title, List<Widget> content) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Palette.white,
      sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null,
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
      Text(topic.description, style: lettering(16)),
      detail('추천 근거', evidence),
      detail('오늘 건넬 질문', topic.question),
      detail('함께할 활동', topic.activity),
    ]);
  }

  void showUsage() => showPanel('사용관리', [
    Text(
      '오늘 사용 ${durationText(todayMinutes)}',
      style: lettering(21, weight: FontWeight.w700),
    ),
    for (final topic in Topic.values)
      detail(
        topic == Topic.video ? 'YouTube' : topic.title,
        '오늘 ${topic.today}분',
      ),
    detail('관리 목표', '오늘의 목표는 2시간이에요. 이 시안에서는 목표만 표시해요.'),
  ]);

  Widget detail(String title, String body) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 5),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: lettering(15, weight: FontWeight.w700, color: Palette.brand),
        ),
        const SizedBox(height: 4),
        Text(body, style: lettering(16)),
      ],
    ),
  );

  Widget secondaryTab(BuildContext context, int index) {
    final connection = community;
    if (connection != null) {
      if (index == 2) {
        return ConnectedCommunity(
          connection: connection,
          supportId: connection.supportId,
          visible: tab == 2,
          openAccount: () => setState(() => tab = 3),
        );
      }
      if (index == 3) return ParentAccount(connection: connection);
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
        Text(title, style: lettering(28, weight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(
          '예시 데이터  ·  $refreshedAt',
          style: lettering(14, color: Palette.muted),
        ),
        const SizedBox(height: 18),
        if (index == 1) ...[
          RecordsPanel(onOpen: () => showTopic(Topic.game)),
          const SizedBox(height: 16),
          TopicLinks(onTopic: showTopic),
          UsageEntry(onOpen: showUsage),
        ],
        if (index == 2) ...[
          Text('관심사와 관련된 글', style: lettering(18, weight: FontWeight.w700)),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('종이 블록으로 집을 만들었어요'),
            subtitle: const Text('마인크래프트  ·  예시 게시글'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showPanel('종이 블록으로 집을 만들었어요', [
              Text('예시 게시글', style: lettering(14, color: Palette.muted)),
              detail(
                '함께한 활동',
                '종이에 그린 블록을 오려 아이가 상상한 집을 함께 만들었어요. 어떤 방을 더하고 싶은지 물어보니 이야기가 이어졌어요.',
              ),
            ]),
          ),
        ],
        if (index == 3) ...[
          detail('가족', '하린 · 부모 화면 예시'),
          detail('화면에 쓰인 기록', '세 디자인 모두 같은 합성 기록을 사용해요.'),
          detail('글자 크기', '기기의 글자 크기 설정에 맞춰 본문이 커져요.'),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    extendBody: true,
    body: SafeArea(
      bottom: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 12, 5),
            child: Row(
              children: [
                const Icon(Icons.forum_rounded, color: Palette.brand, size: 23),
                const Spacer(),
                PopupMenuButton<HomeDesign>(
                  tooltip: '디자인 변경',
                  initialValue: design,
                  onSelected: (value) => setState(() {
                    design = value;
                    tab = 0;
                  }),
                  itemBuilder: (_) => [
                    for (final value in HomeDesign.values)
                      PopupMenuItem(
                        value: value,
                        child: Text('${value.code} · ${value.label}'),
                      ),
                  ],
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '시안 ${design.code}',
                            style: lettering(14, color: Palette.muted),
                          ),
                          const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 18,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: IndexedStack(
              index: tab,
              children: [
                HomeBody(
                  design: design,
                  onTopic: showTopic,
                  onUsage: showUsage,
                ),
                for (var i = 1; i < ParentTabBar.tabs.length; i++)
                  Builder(builder: (context) => secondaryTab(context, i)),
              ],
            ),
          ),
        ],
      ),
    ),
    bottomNavigationBar: ParentTabBar(
      selectedIndex: tab,
      onSelected: (value) => setState(() => tab = value),
    ),
  );
}
