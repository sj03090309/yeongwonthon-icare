import 'package:material_ui/material_ui.dart';

import 'design.dart';

class HomeBody extends StatefulWidget {
  const HomeBody({super.key});

  @override
  State<HomeBody> createState() => _HomeBodyState();
}

class _HomeBodyState extends State<HomeBody> {
  final _game = ExpansibleController();
  final _video = ExpansibleController();
  final _scroll = ScrollController();
  final _gameHeader = GlobalKey();

  @override
  void dispose() {
    _game.dispose();
    _video.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _showGameEvidence() {
    _game.expand();
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 260);
    final header = _gameHeader.currentContext;
    if (header != null) {
      Scrollable.ensureVisible(
        header,
        duration: duration,
        curve: Curves.easeOutCubic,
      );
    } else if (duration == Duration.zero) {
      _scroll.jumpTo(0);
    } else {
      _scroll.animateTo(0, duration: duration, curve: Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      controller: _scroll,
      primary: false,
      padding: EdgeInsets.fromLTRB(
        20,
        2,
        20,
        16 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        Text('하린의 오늘', style: lettering(28, weight: FontWeight.w800)),
        const SizedBox(height: 3),
        Text(
          '11월 28일  ·  $refreshedAt  ·  예시 데이터',
          style: lettering(13, color: Palette.muted),
        ),
        const SizedBox(height: 16),
        Text('요즘 관심사', style: lettering(18, weight: FontWeight.w700)),
        const SizedBox(height: 8),
        _InterestCard(
          key: const PageStorageKey(Topic.game),
          topic: Topic.game,
          controller: _game,
          headerKey: _gameHeader,
        ),
        _InterestCard(
          key: const PageStorageKey(Topic.video),
          topic: Topic.video,
          controller: _video,
        ),
        ListenableBuilder(
          listenable: _game,
          builder: (context, child) =>
              _game.isExpanded ? const SizedBox.shrink() : child!,
          child: Padding(
            padding: const EdgeInsets.only(top: 14),
            child: QuestionPanel(onOpen: _showGameEvidence),
          ),
        ),
      ],
    );
  }
}

class QuestionPanel extends StatelessWidget {
  const QuestionPanel({super.key, required this.onOpen});
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    const shape = BorderRadius.only(
      topLeft: Radius.circular(20),
      topRight: Radius.circular(20),
      bottomLeft: Radius.circular(5),
      bottomRight: Radius.circular(20),
    );
    return Material(
      color: Palette.white,
      borderRadius: shape,
      child: InkWell(
        borderRadius: shape,
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.chat_bubble_outline_rounded,
                    size: 18,
                    color: Palette.forest,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      '오늘 건넬 질문',
                      style: lettering(15, weight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              Text(
                Topic.game.question.replaceFirst(' ', '\n'),
                semanticsLabel: Topic.game.question,
                style: lettering(20, weight: FontWeight.w800, height: 1.35),
              ),
              const SizedBox(height: 7),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      '추천 근거 보기',
                      style: lettering(14, weight: FontWeight.w600),
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: Palette.ink,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class TopicLinks extends StatelessWidget {
  const TopicLinks({super.key, required this.onTopic});
  final ValueChanged<Topic> onTopic;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('요즘 관심사', style: lettering(18, weight: FontWeight.w700)),
      const SizedBox(height: 4),
      Wrap(
        spacing: 8,
        runSpacing: 2,
        children: [
          for (final topic in Topic.values)
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                backgroundColor: Palette.white,
                side: const BorderSide(color: Palette.line),
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              icon: Icon(topic.icon, size: 17, color: Palette.forest),
              label: Text(
                topic.title,
                style: lettering(14, weight: FontWeight.w600),
              ),
              onPressed: () => onTopic(topic),
            ),
        ],
      ),
    ],
  );
}

class _InterestCard extends StatelessWidget {
  const _InterestCard({
    super.key,
    required this.topic,
    required this.controller,
    this.headerKey,
  });

  final Topic topic;
  final ExpansibleController controller;
  final Key? headerKey;

  @override
  Widget build(BuildContext context) {
    final featured = topic == Topic.game;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Expansible(
        controller: controller,
        maintainState: false,
        animationStyle: MediaQuery.disableAnimationsOf(context)
            ? AnimationStyle.noAnimation
            : const AnimationStyle(
                duration: Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                reverseCurve: Curves.easeInCubic,
              ),
        headerBuilder: (context, animation) {
          final chevron = RotationTransition(
            turns: animation.drive(Tween<double>(begin: 0, end: .5)),
            child: Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 22,
              color: featured ? Palette.mint : Palette.ink,
            ),
          );
          return Semantics(
            key: headerKey,
            container: true,
            button: true,
            expanded: controller.isExpanded,
            onTap: controller.toggle,
            child: Material(
              color: featured ? Palette.forest : Colors.transparent,
              child: InkWell(
                onTap: controller.toggle,
                excludeFromSemantics: true,
                child: featured
                    ? _FeaturedInterestHeader(chevron: chevron)
                    : _VideoInterestHeader(chevron: chevron),
              ),
            ),
          );
        },
        bodyBuilder: (context, animation) => Semantics(
          container: true,
          explicitChildNodes: true,
          child: _InterestDetail(topic: topic),
        ),
      ),
    );
  }
}

class _FeaturedInterestHeader extends StatelessWidget {
  const _FeaturedInterestHeader({required this.chevron});

  final Widget chevron;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                Topic.game.title,
                style: lettering(
                  24,
                  weight: FontWeight.w800,
                  color: Palette.white,
                ),
              ),
              const SizedBox(height: 4),
              Text('이틀 연속 이용', style: lettering(15, color: Palette.mint)),
            ],
          ),
        ),
        if (MediaQuery.textScalerOf(context).scale(16) < 24)
          const TopicBlocks(),
        chevron,
      ],
    ),
  );
}

class _VideoInterestHeader extends StatelessWidget {
  const _VideoInterestHeader({required this.chevron});

  final Widget chevron;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
    child: Row(
      children: [
        const Icon(
          Icons.smart_display_outlined,
          size: 22,
          color: Palette.brand,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            Topic.video.title,
            style: lettering(16, weight: FontWeight.w600),
          ),
        ),
        Text(
          '${Topic.video.today}분',
          style: lettering(15, color: Palette.muted),
        ),
        chevron,
      ],
    ),
  );
}

class _InterestDetail extends StatelessWidget {
  const _InterestDetail({required this.topic});

  final Topic topic;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Palette.white,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(topic.description, style: lettering(15, color: Palette.muted)),
          const SizedBox(height: 12),
          Text('이용 기록', style: lettering(14, weight: FontWeight.w700)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (topic == Topic.game)
                _UsagePill(day: '어제', minutes: topic.yesterday),
              _UsagePill(day: '오늘', minutes: topic.today),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            '오늘 건넬 질문',
            style: lettering(
              14,
              weight: FontWeight.w700,
              color: Palette.forest,
            ),
          ),
          const SizedBox(height: 4),
          Text(topic.question, style: lettering(17, weight: FontWeight.w700)),
          const SizedBox(height: 10),
          const Divider(height: 1, color: Palette.line),
          const SizedBox(height: 9),
          Text(
            '함께할 활동',
            style: lettering(
              14,
              weight: FontWeight.w700,
              color: Palette.forest,
            ),
          ),
          const SizedBox(height: 4),
          Text(topic.activity, style: lettering(15)),
        ],
      ),
    ),
  );
}

class _UsagePill extends StatelessWidget {
  const _UsagePill({required this.day, required this.minutes});

  final String day;
  final int minutes;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Palette.mint,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      child: Text(
        '$day $minutes분',
        style: lettering(14, weight: FontWeight.w600, color: Palette.forest),
      ),
    ),
  );
}

class RecordsPanel extends StatelessWidget {
  const RecordsPanel({super.key, required this.onOpen});
  final VoidCallback onOpen;
  @override
  Widget build(BuildContext context) {
    final game = Topic.game;
    return Material(
      color: Palette.blue,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '이틀간의 이용 기록',
                      style: lettering(20, weight: FontWeight.w800),
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, size: 21),
                ],
              ),
              const SizedBox(height: 3),
              Text('마인크래프트 이용시간', style: lettering(15, color: Palette.muted)),
              const SizedBox(height: 11),
              for (final day in [('어제', game.yesterday), ('오늘', game.today)])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Text(day.$1, style: lettering(14)),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: day.$2 / game.today,
                            child: Container(
                              height: 11,
                              decoration: BoxDecoration(
                                color: day.$1 == '오늘'
                                    ? Palette.brand
                                    : const Color(0xFF96B8BF),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        '${day.$2}분',
                        style: lettering(15, weight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
