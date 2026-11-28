import 'package:material_ui/material_ui.dart';

import 'design.dart';

class HomeBody extends StatelessWidget {
  const HomeBody({
    super.key,
    required this.design,
    required this.onTopic,
    required this.onUsage,
  });
  final HomeDesign design;
  final ValueChanged<Topic> onTopic;
  final VoidCallback onUsage;

  @override
  Widget build(BuildContext context) {
    final features = switch (design) {
      HomeDesign.conversation => <Widget>[
        const SituationLine(),
        QuestionPanel(onOpen: () => onTopic(Topic.game), featured: true),
        TopicLinks(onTopic: onTopic),
      ],
      HomeDesign.interests => <Widget>[
        InterestShelf(onTopic: onTopic),
        QuestionPanel(onOpen: () => onTopic(Topic.game)),
        const SituationLine(),
      ],
      HomeDesign.records => <Widget>[
        RecordsPanel(onOpen: () => onTopic(Topic.game)),
        QuestionPanel(onOpen: () => onTopic(Topic.game)),
        TopicLinks(onTopic: onTopic),
      ],
    };
    return ListView(
      key: ValueKey(design),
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
        for (final feature in features) ...[
          feature,
          const SizedBox(height: 14),
        ],
        UsageEntry(onOpen: onUsage),
      ],
    );
  }
}

class SituationLine extends StatelessWidget {
  const SituationLine({super.key});
  @override
  Widget build(BuildContext context) => Row(
    children: [
      const StatusFace(size: 34),
      const SizedBox(width: 10),
      Expanded(child: Text(baseline, style: lettering(15))),
    ],
  );
}

class QuestionPanel extends StatelessWidget {
  const QuestionPanel({super.key, required this.onOpen, this.featured = false});
  final VoidCallback onOpen;
  final bool featured;

  @override
  Widget build(BuildContext context) {
    const shape = BorderRadius.only(
      topLeft: Radius.circular(20),
      topRight: Radius.circular(20),
      bottomLeft: Radius.circular(5),
      bottomRight: Radius.circular(20),
    );
    return Material(
      color: featured ? Palette.butter : Palette.white,
      borderRadius: shape,
      child: InkWell(
        borderRadius: shape,
        onTap: onOpen,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            featured ? 21 : 17,
            featured ? 19 : 13,
            17,
            featured ? 17 : 13,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    featured
                        ? Icons.forum_outlined
                        : Icons.chat_bubble_outline_rounded,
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
              SizedBox(height: featured ? 12 : 7),
              Text(
                Topic.game.question.replaceFirst(' ', '\n'),
                semanticsLabel: Topic.game.question,
                style: lettering(
                  featured ? 27 : 20,
                  weight: FontWeight.w800,
                  height: 1.35,
                ),
              ),
              SizedBox(height: featured ? 14 : 7),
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

class InterestShelf extends StatelessWidget {
  const InterestShelf({super.key, required this.onTopic});
  final ValueChanged<Topic> onTopic;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('요즘 관심사', style: lettering(18, weight: FontWeight.w700)),
      const SizedBox(height: 8),
      Material(
        color: Palette.forest,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => onTopic(Topic.game),
          child: Padding(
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
                      Text(
                        '이틀 연속 이용',
                        style: lettering(15, color: Palette.mint),
                      ),
                    ],
                  ),
                ),
                if (MediaQuery.textScalerOf(context).scale(16) < 24)
                  const TopicBlocks(),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: Palette.mint,
                ),
              ],
            ),
          ),
        ),
      ),
      Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => onTopic(Topic.video),
          child: Padding(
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
                const Icon(Icons.chevron_right_rounded, size: 20),
              ],
            ),
          ),
        ),
      ),
    ],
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
              const SizedBox(height: 12),
              Row(
                children: [
                  const StatusFace(size: 25),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      baseline,
                      style: lettering(13, color: Palette.ink),
                    ),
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

class UsageEntry extends StatelessWidget {
  const UsageEntry({super.key, required this.onOpen});
  final VoidCallback onOpen;
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    child: InkWell(
      onTap: onOpen,
      borderRadius: BorderRadius.circular(10),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 50),
        child: Row(
          children: [
            const Icon(Icons.timer_outlined, color: Palette.forest, size: 21),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '사용관리',
                style: lettering(16, weight: FontWeight.w700),
              ),
            ),
            Text(
              '오늘 ${durationText(todayMinutes)}',
              style: lettering(14, color: Palette.muted),
            ),
            const Icon(Icons.chevron_right_rounded, size: 20),
          ],
        ),
      ),
    ),
  );
}
