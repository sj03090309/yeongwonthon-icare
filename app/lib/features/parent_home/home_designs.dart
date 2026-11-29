import 'package:material_ui/material_ui.dart';

import 'design.dart';
import 'usage_day.dart';

class HomeBody extends StatefulWidget {
  const HomeBody({super.key, this.onTopic});

  final ValueChanged<Topic>? onTopic;

  @override
  State<HomeBody> createState() => _HomeBodyState();
}

class _HomeBodyState extends State<HomeBody> {
  final _game = ExpansibleController();
  final _video = ExpansibleController();

  @override
  void dispose() {
    _game.dispose();
    _video.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Palette.of(context);
    return ListView(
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
          style: lettering(13, color: colors.muted),
        ),
        const SizedBox(height: 16),
        Text('요즘 관심사', style: lettering(18, weight: FontWeight.w700)),
        const SizedBox(height: 8),
        Material(
          color: colors.white,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              _InterestRow(
                key: const PageStorageKey(Topic.game),
                topic: Topic.game,
                controller: _game,
                onTopic: widget.onTopic,
              ),
              Divider(
                height: 1,
                thickness: 1,
                indent: 44,
                endIndent: 14,
                color: colors.line,
              ),
              _InterestRow(
                key: const PageStorageKey(Topic.video),
                topic: Topic.video,
                controller: _video,
                onTopic: widget.onTopic,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        ConversationCard(question: Topic.game.question),
      ],
    );
  }
}

class ConversationCard extends StatelessWidget {
  const ConversationCard({super.key, required this.question});
  final String question;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Palette.of(context).conversationPaper,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              '오늘 건넬 질문',
              style: lettering(
                13,
                weight: FontWeight.w600,
                color: Palette.of(context).conversationInk,
              ),
            ),
          ),
          const SizedBox(height: 5),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.textScalerOf(context).scale(280),
            ),
            child: KoreanText(
              question,
              style: lettering(
                21,
                color: Palette.of(context).conversationInk,
                weight: FontWeight.w700,
                height: 1.36,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _InterestRow extends StatelessWidget {
  const _InterestRow({
    super.key,
    required this.topic,
    required this.controller,
    required this.onTopic,
  });

  final Topic topic;
  final ExpansibleController controller;
  final ValueChanged<Topic>? onTopic;

  @override
  Widget build(BuildContext context) {
    final colors = Palette.of(context);
    final featured = topic == Topic.game;
    return Expansible(
      controller: controller,
      maintainState: false,
      animationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : const AnimationStyle(
              duration: Duration(milliseconds: 240),
              reverseDuration: Duration(milliseconds: 210),
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            ),
      headerBuilder: (context, animation) => Semantics(
        container: true,
        button: true,
        expanded: controller.isExpanded,
        onTap: controller.toggle,
        child: InkWell(
          onTap: controller.toggle,
          excludeFromSemantics: true,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  Icon(topic.icon, size: 20, color: colors.brand),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          topic.title,
                          style: lettering(
                            featured ? 18 : 16,
                            weight: featured
                                ? FontWeight.w700
                                : FontWeight.w600,
                          ),
                        ),
                        if (featured)
                          Text(
                            '이틀 연속 이용',
                            style: lettering(13, color: colors.muted),
                          ),
                      ],
                    ),
                  ),
                  if (!featured) ...[
                    const SizedBox(width: 8),
                    Text(
                      '${topic.today}분',
                      style: lettering(14, color: colors.muted),
                    ),
                  ],
                  const SizedBox(width: 6),
                  RotationTransition(
                    turns: animation.drive(Tween<double>(begin: 0, end: .5)),
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 20,
                      color: colors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      bodyBuilder: (context, animation) => Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(44, 0, 14, 13),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!featured)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    'YouTube 앱 이용 기록',
                    style: lettering(13, color: colors.muted),
                  ),
                ),
              Wrap(
                spacing: 14,
                runSpacing: 4,
                children: [
                  if (featured)
                    _dailyMinutes('어제', topic.yesterday, colors.muted),
                  _dailyMinutes('오늘', topic.today, colors.muted),
                ],
              ),
              if (onTopic case final openTopic?)
                TextButton(
                  onPressed: () => openTopic(topic),
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    foregroundColor: colors.forest,
                  ),
                  child: const Text('대화와 활동 보기'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dailyMinutes(String day, int minutes, Color color) =>
      Text('$day $minutes분', style: lettering(14, color: color));
}

class RecordsPanel extends StatelessWidget {
  const RecordsPanel({super.key, required this.onOpen});
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = Palette.of(context);
    final game = Topic.game;
    return Material(
      color: colors.white,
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
                      style: lettering(16, weight: FontWeight.w700),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: colors.muted,
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                formatUsageDuration(
                  game.total * Duration.millisecondsPerMinute,
                ),
                style: lettering(26, weight: FontWeight.w800),
              ),
              Text('마인크래프트 이용시간', style: lettering(13, color: colors.muted)),
              const SizedBox(height: 13),
              for (final (day, minutes) in [
                ('어제', game.yesterday),
                ('오늘', game.today),
              ])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Text(day, style: lettering(14, color: colors.muted)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: FractionallySizedBox(
                            widthFactor: minutes / game.today,
                            child: Container(
                              height: 5,
                              decoration: BoxDecoration(
                                color: colors.brand,
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '$minutes분',
                        style: lettering(14, weight: FontWeight.w600),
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
