import 'package:material_ui/material_ui.dart';

import 'design.dart';

class CommunityPostPage extends StatelessWidget {
  const CommunityPostPage({super.key, required this.content, this.onRefresh});

  const CommunityPostPage.example({super.key})
    : onRefresh = null,
      content = const CommunityPostArticle(
        title: exampleTitle,
        byline: '마인크래프트  ·  예시 게시글',
        section: '함께한 활동',
        body:
            '종이에 그린 블록을 오려 아이가 상상한 집을 함께 만들었어요. 어떤 방을 더하고 싶은지 물어보니 이야기가 이어졌어요.',
      );

  static const exampleTitle = '종이 블록으로 집을 만들었어요';
  final Widget content;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('게시글'),
      actions: [
        if (onRefresh != null)
          IconButton(
            tooltip: '새로고침',
            icon: const Icon(Icons.refresh),
            onPressed: onRefresh,
          ),
      ],
    ),
    body: SafeArea(top: false, child: _articleBody(context)),
  );

  Widget _articleBody(BuildContext context) {
    final animation = ModalRoute.of(context)?.animation;
    // Use the route clock so system Back can reverse or cancel the motion.
    final position =
        animation == null || MediaQuery.disableAnimationsOf(context)
        ? const AlwaysStoppedAnimation(Offset.zero)
        : animation
              .drive(CurveTween(curve: Curves.easeOutCubic))
              .drive(Tween(begin: const Offset(0, .025), end: Offset.zero));
    return SlideTransition(position: position, child: content);
  }
}

class CommunityPostArticle extends StatelessWidget {
  const CommunityPostArticle({
    super.key,
    required this.title,
    required this.byline,
    required this.body,
    this.section,
    this.footer = const [],
  });

  final String title, byline, body;
  final String? section;
  final List<Widget> footer;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      Semantics(
        header: true,
        child: Text(title, style: lettering(23, weight: FontWeight.w800)),
      ),
      const SizedBox(height: 4),
      Text(byline, style: lettering(13, color: Palette.muted)),
      const SizedBox(height: 20),
      if (section case final heading?) ...[
        Text(heading, style: lettering(15, weight: FontWeight.w700)),
        const SizedBox(height: 4),
      ],
      Text(body, style: lettering(16, height: 1.55)),
      ...footer,
    ],
  );
}
