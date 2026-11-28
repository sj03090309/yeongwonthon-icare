import 'package:material_ui/material_ui.dart';

enum HomeDesign {
  conversation('A', '대화 먼저'),
  interests('B', '관심사 먼저'),
  records('C', '기록 먼저');

  const HomeDesign(this.code, this.label);
  final String code;
  final String label;
}

abstract final class Palette {
  static const paper = Color(0xFFF4F8F5);
  static const white = Color(0xFFFFFFFF);
  static const ink = Color(0xFF203A30);
  static const muted = Color(0xFF53675C);
  static const brand = Color(0xFF467B65);
  static const forest = Color(0xFF244D3C);
  static const mint = Color(0xFFDCEFE2);
  static const butter = Color(0xFFFFF0C7);
  static const blue = Color(0xFFE3EEF7);
  static const line = Color(0xFFD4DFD7);
}

enum Topic {
  game(
    '마인크래프트',
    '어제와 오늘 모두 이용했어요.',
    '마인크래프트에서 어떤 걸 만들어 보고 싶어?',
    '블록을 놓고 여러 공간을 만들어 볼 수 있는 게임이에요.',
    '종이 블록으로 만들고 싶은 집을 함께 그려 보세요.',
    Icons.view_in_ar_outlined,
    60,
    90,
  ),
  video(
    '영상 콘텐츠',
    'YouTube를 오늘 30분 이용했어요.',
    '요즘 같이 보고 싶은 영상이 있어?',
    'YouTube 이용시간으로 알 수 있는 넓은 관심 주제예요.',
    '주말에 함께 볼 영상 한 편을 같이 골라 보세요.',
    Icons.smart_display_outlined,
    0,
    30,
  );

  const Topic(
    this.title,
    this.evidence,
    this.question,
    this.description,
    this.activity,
    this.icon,
    this.yesterday,
    this.today,
  );
  final String title, evidence, question, description, activity;
  final IconData icon;
  final int yesterday, today;
  int get total => yesterday + today;
}

const refreshedAt = '18:40 기준';
const baseline = '평소와 비교할 기록을 모으고 있어요.';
int get todayMinutes => Topic.values.fold(0, (sum, t) => sum + t.today);

String durationText(int minutes) {
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  if (hours == 0) return '$rest분';
  return rest == 0 ? '$hours시간' : '$hours시간 $rest분';
}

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

class StatusFace extends StatelessWidget {
  const StatusFace({super.key, this.size = 38});
  final double size;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return ExcludeSemantics(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: reduced ? 1 : 0.76, end: 1),
        duration: reduced ? Duration.zero : const Duration(milliseconds: 400),
        curve: Curves.easeOutCubic,
        builder: (_, value, child) =>
            Transform.scale(scale: value, child: child),
        child: CustomPaint(
          size: Size.square(size),
          painter: const _FacePainter(),
        ),
      ),
    );
  }
}

class _FacePainter extends CustomPainter {
  const _FacePainter();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 40);
    final fill = Paint()..color = Palette.mint;
    canvas.drawCircle(const Offset(20, 20), 19, fill);
    final pen = Paint()
      ..color = Palette.forest
      ..strokeWidth = 2.1
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(14, 16), const Offset(14, 18), pen);
    canvas.drawLine(const Offset(25, 16), const Offset(25, 18), pen);
    canvas.drawLine(const Offset(17, 24), const Offset(22, 24), pen);
  }

  @override
  bool shouldRepaint(_FacePainter oldDelegate) => false;
}

class TopicBlocks extends StatelessWidget {
  const TopicBlocks({super.key});
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: const Size(92, 70),
      painter: const _BlockPainter(),
    ),
  );
}

class _BlockPainter extends CustomPainter {
  const _BlockPainter();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 92, size.height / 70);
    final fill = Paint()..isAntiAlias = true;
    void tile(double x, double y, Color lid, Color left, Color right) {
      const dx = 17.0, dy = 8.0, h = 17.0;
      void face(List<Offset> points, Color color) {
        fill.color = color;
        canvas.drawPath(Path()..addPolygon(points, true), fill);
      }

      final a = Offset(x, y),
          b = Offset(x + dx, y + dy),
          c = Offset(x, y + 2 * dy),
          d = Offset(x - dx, y + dy);
      const drop = Offset(0, h);
      face([d, c, c + drop, d + drop], left);
      face([c, b, b + drop, c + drop], right);
      face([a, b, c, d], lid);
    }

    const light = Color(0xFFB3D9B9),
        middle = Color(0xFF80B68B),
        dark = Color(0xFF54866B);
    tile(62, 20, light, middle, dark);
    tile(28, 20, light, middle, dark);
    tile(45, 28, light, middle, dark);
    tile(
      45,
      11,
      const Color(0xFFFFE29D),
      const Color(0xFFE6BD73),
      const Color(0xFFBD945C),
    );
  }

  @override
  bool shouldRepaint(_BlockPainter oldDelegate) => false;
}
