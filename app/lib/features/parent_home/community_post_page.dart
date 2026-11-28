import 'package:material_ui/material_ui.dart';

import '../billing/billing_data.dart';
import '../billing/billing_page.dart';
import 'design.dart';

class CommunityPostPage extends StatelessWidget {
  const CommunityPostPage({
    super.key,
    required this.content,
    this.onRefresh,
    this.onReport,
  });

  const CommunityPostPage.example({super.key})
    : onRefresh = null,
      onReport = null,
      content = const CommunityPostArticle(
        title: exampleTitle,
        byline: exampleByline,
        body:
            '종이에 그린 블록을 오려 아이가 상상한 집을 함께 만들었어요.\n\n'
            '어떤 방을 더하고 싶은지 물어보니 이야기가 이어졌어요.',
      );

  static const exampleTitle = '종이 블록으로 집을 만들었어요';
  static const exampleByline = '마인크래프트 · 예시 게시글';
  final Widget content;
  final VoidCallback? onRefresh, onReport;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      actions: [
        if (onReport case final report?)
          PopupMenuButton<_ArticleAction>(
            tooltip: '게시글 더보기',
            icon: const Icon(Icons.more_horiz),
            onSelected: (action) {
              switch (action) {
                case _ArticleAction.refresh:
                  onRefresh?.call();
                case _ArticleAction.report:
                  report();
              }
            },
            itemBuilder: (_) => [
              if (onRefresh != null)
                const PopupMenuItem(
                  value: _ArticleAction.refresh,
                  child: Text('새로고침'),
                ),
              const PopupMenuItem(
                value: _ArticleAction.report,
                child: Text('글 신고'),
              ),
            ],
          )
        else if (onRefresh != null)
          IconButton(
            tooltip: '새로고침',
            icon: const Icon(Icons.refresh),
            onPressed: onRefresh,
          ),
      ],
    ),
    body: SafeArea(top: false, child: content),
  );
}

enum _ArticleAction { refresh, report }

class CommunityListRow extends StatelessWidget {
  const CommunityListRow({
    super.key,
    required this.title,
    required this.byline,
    required this.onTap,
    this.authorBadge,
  });

  final String title, byline;
  final BillingPlanId? authorBadge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: lettering(17, weight: FontWeight.w700)),
          const SizedBox(height: 3),
          _CommunityByline(byline, authorBadge),
        ],
      ),
    ),
  );
}

class CommunityPostArticle extends StatelessWidget {
  const CommunityPostArticle({
    super.key,
    required this.title,
    required this.byline,
    required this.body,
    this.authorBadge,
    this.footer = const [],
  });

  final String title, byline, body;
  final BillingPlanId? authorBadge;
  final List<Widget> footer;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 600),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: lettering(24, weight: FontWeight.w800, height: 1.32),
            ),
          ),
          const SizedBox(height: 5),
          _CommunityByline(byline, authorBadge),
          const SizedBox(height: 21),
          KoreanText(
            body,
            style: lettering(16, weight: FontWeight.w400, height: 1.62),
          ),
          ...footer,
        ],
      ),
    ),
  );
}

class _CommunityByline extends StatelessWidget {
  const _CommunityByline(this.author, this.badge);

  final String author;
  final BillingPlanId? badge;

  @override
  Widget build(BuildContext context) {
    final name = Text(author, style: lettering(13, color: Palette.muted));
    final level = badge;
    if (level == null || level == BillingPlanId.basic) return name;
    return Wrap(
      spacing: 7,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [name, BillingPlanBadge(level)],
    );
  }
}
