import 'package:material_ui/material_ui.dart';

const parentFontFamily = 'Pretendard';

abstract final class Palette {
  static const paper = Color(0xFFF4F8F5);
  static const white = Color(0xFFFFFFFF);
  static const ink = Color(0xFF203A30);
  static const muted = Color(0xFF53675C);
  static const brand = Color(0xFF467B65);
  static const forest = Color(0xFF244D3C);
  static const mint = Color(0xFFDCEFE2);
  static const line = Color(0xFFD4DFD7);
  static const conversationPaper = Color(0xFFFCF1D9);
  static const conversationInk = Color(0xFF3E3624);

  static IcareColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? IcareColors.dark
      : IcareColors.light;
}

class IcareColors {
  const IcareColors._({
    required this.paper,
    required this.white,
    required this.ink,
    required this.muted,
    required this.brand,
    required this.forest,
    required this.mint,
    required this.line,
    required this.conversationPaper,
    required this.conversationInk,
    required this.onForest,
    required this.onBrand,
  });

  final Color paper, white, ink, muted, brand, forest, mint, line;
  final Color conversationPaper, conversationInk, onForest, onBrand;

  static const light = IcareColors._(
    paper: Palette.paper,
    white: Palette.white,
    ink: Palette.ink,
    muted: Palette.muted,
    brand: Palette.brand,
    forest: Palette.forest,
    mint: Palette.mint,
    line: Palette.line,
    conversationPaper: Palette.conversationPaper,
    conversationInk: Palette.conversationInk,
    onForest: Palette.white,
    onBrand: Palette.white,
  );

  static const dark = IcareColors._(
    paper: Color(0xFF141D18),
    white: Color(0xFF202C25),
    ink: Color(0xFFE7F1EA),
    muted: Color(0xFFB8CBBF),
    brand: Color(0xFF88C4A5),
    forest: Color(0xFFAFE0C4),
    mint: Color(0xFF294337),
    line: Color(0xFF40564A),
    conversationPaper: Color(0xFF403726),
    conversationInk: Color(0xFFF5E8CD),
    onForest: Color(0xFF173225),
    onBrand: Color(0xFF152F22),
  );
}

enum Topic {
  game(
    '마인크래프트',
    '마인크래프트에서 어떤 걸 만들어 보고 싶어?',
    '종이 블록으로 만들고 싶은 집을 함께 그려 보세요.',
    Icons.view_in_ar_outlined,
    60,
    90,
  ),
  video(
    '영상 콘텐츠',
    '요즘 같이 보고 싶은 영상이 있어?',
    '주말에 함께 볼 영상 한 편을 같이 골라 보세요.',
    Icons.smart_display_outlined,
    0,
    30,
  );

  const Topic(
    this.title,
    this.question,
    this.activity,
    this.icon,
    this.yesterday,
    this.today,
  );
  final String title, question, activity;
  final IconData icon;
  final int yesterday, today;
  int get total => yesterday + today;
}

const refreshedAt = '18:40 기준';

TextStyle lettering(
  double size, {
  FontWeight weight = FontWeight.w500,
  Color? color,
  double height = 1.42,
}) {
  return TextStyle(
    fontSize: size,
    fontWeight: weight,
    color: color,
    height: height,
    letterSpacing: size >= 20 ? -0.75 : -0.24,
  );
}

class IcareScreenHeading extends StatelessWidget {
  const IcareScreenHeading(this.title, {super.key, this.action});

  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Semantics(
          container: true,
          header: true,
          child: Text(
            title,
            style: lettering(32, weight: FontWeight.w800, height: 1.2),
          ),
        ),
      ),
      ?action,
    ],
  );
}

class IcareInsetGroup extends StatelessWidget {
  const IcareInsetGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
    color: Palette.of(context).white,
    borderRadius: BorderRadius.circular(16),
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, child) in children.indexed) ...[
          if (index > 0)
            Divider(
              height: 1,
              indent: 16,
              endIndent: 16,
              color: Palette.of(context).line,
            ),
          child,
        ],
      ],
    ),
  );
}

class IcareInsetAction extends StatelessWidget {
  const IcareInsetAction({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    return Semantics(
      container: true,
      enabled: onTap != null,
      button: true,
      child: ListTile(
        onTap: onTap,
        enabled: onTap != null,
        minTileHeight: 54,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
        leading: Icon(icon, size: 21, color: palette.brand),
        title: Text(
          title,
          style: lettering(
            16,
            weight: FontWeight.w700,
            color: onTap == null ? palette.muted : palette.ink,
          ),
        ),
        subtitle: subtitle == null
            ? null
            : Text(subtitle!, style: lettering(14, color: palette.muted)),
        trailing: Icon(Icons.chevron_right_rounded, color: palette.muted),
      ),
    );
  }
}

class KoreanText extends StatelessWidget {
  const KoreanText(this.text, {super.key, required this.style});

  final String text;
  final TextStyle style;
  static final _word = RegExp(r'[가-힣]{2,}');

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final fontSize =
          style.fontSize ?? DefaultTextStyle.of(context).style.fontSize ?? 14;
      final scaledSize = MediaQuery.textScalerOf(context).scale(fontSize);
      // Keep short Korean words together. A long unbroken word must still wrap
      // if it cannot fit on a line, especially with large system text.
      final wrapped = text.replaceAllMapped(_word, (match) {
        final word = match.group(0)!;
        return word.length * scaledSize <= constraints.maxWidth
            ? word.split('').join('\u2060')
            : word;
      });
      return Text(wrapped, semanticsLabel: text, style: style);
    },
  );
}
