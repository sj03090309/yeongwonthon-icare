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
    this.refreshing = false,
  });

  const CommunityPostPage.example({super.key})
    : onRefresh = null,
      onReport = null,
      refreshing = false,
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
  final Future<void> Function()? onRefresh;
  final VoidCallback? onReport;
  final bool refreshing;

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
                PopupMenuItem(
                  value: _ArticleAction.refresh,
                  enabled: !refreshing,
                  child: Text(refreshing ? '새로고치는 중' : '새로고침'),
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
            onPressed: refreshing ? null : onRefresh,
          ),
      ],
    ),
    body: SafeArea(
      top: false,
      child: onRefresh != null
          ? RefreshIndicator(
              onRefresh: onRefresh!,
              semanticsLabel: '글 새로고침',
              child: content,
            )
          : content,
    ),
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
    this.tags = const [],
    this.padding = const EdgeInsets.symmetric(vertical: 14),
  });

  final String title, byline;
  final List<String> tags;
  final BillingPlanId? authorBadge;
  final VoidCallback onTap;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: lettering(17, weight: FontWeight.w700)),
                const SizedBox(height: 4),
                _CommunityByline(byline, authorBadge),
                if (tags.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  _CommunityTags(tags.take(2)),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(Icons.chevron_right, color: Palette.of(context).muted, size: 20),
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
    this.tags = const [],
    this.notice,
    this.comments = const [],
    this.onWriteComment,
  });

  final String title, byline, body;
  final List<String> tags;
  final BillingPlanId? authorBadge;
  final Widget? notice;
  final List<Widget> comments;
  final VoidCallback? onWriteComment;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 600),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        children: [
          ?notice,
          Semantics(
            header: true,
            child: Text(
              title,
              style: lettering(24, weight: FontWeight.w800, height: 1.32),
            ),
          ),
          const SizedBox(height: 5),
          _CommunityByline(byline, authorBadge),
          if (tags.isNotEmpty) ...[
            const SizedBox(height: 7),
            _CommunityTags(tags),
          ],
          const SizedBox(height: 21),
          KoreanText(
            body,
            style: lettering(16, weight: FontWeight.w400, height: 1.62),
          ),
          const SizedBox(height: 28),
          Divider(height: 1, color: Palette.of(context).line),
          const SizedBox(height: 14),
          Semantics(
            header: true,
            child: Text(
              comments.isEmpty ? '댓글' : '댓글 ${comments.length}',
              style: lettering(17, weight: FontWeight.w700),
            ),
          ),
          if (comments.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                '아직 댓글이 없어요.',
                style: lettering(14, color: Palette.of(context).muted),
              ),
            ),
          for (final (index, comment) in comments.indexed) ...[
            if (index > 0) Divider(height: 1, color: Palette.of(context).line),
            comment,
          ],
          if (onWriteComment case final write?)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: write,
                icon: const Icon(Icons.mode_comment_outlined),
                label: const Text('댓글 쓰기'),
              ),
            ),
        ],
      ),
    ),
  );
}

class _CommunityTags extends StatelessWidget {
  const _CommunityTags(this.tags);

  final Iterable<String> tags;

  @override
  Widget build(BuildContext context) => Text(
    tags.join(' · '),
    style: lettering(
      13,
      weight: FontWeight.w600,
      color: Palette.of(context).forest,
    ),
  );
}

class _CommunityByline extends StatelessWidget {
  const _CommunityByline(this.author, this.badge);

  final String author;
  final BillingPlanId? badge;

  @override
  Widget build(BuildContext context) {
    final name = Text(
      author,
      style: lettering(13, color: Palette.of(context).muted),
    );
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
