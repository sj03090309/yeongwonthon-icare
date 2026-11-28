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
  Color color = Palette.ink,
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
