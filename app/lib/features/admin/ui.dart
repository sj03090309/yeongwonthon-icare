import 'package:material_ui/material_ui.dart';

const paper = Color(0xfff5f5f7),
    white = Color(0xffffffff),
    ink = Color(0xff1d1d1f),
    muted = Color(0xff63636a),
    line = Color(0xffdcdce1),
    track = Color(0xffededf0);
const accent = Color(0xff0066cc),
    accentTint = Color(0xffedf4ff),
    chartSecondary = Color(0xff80769b),
    healthy = Color(0xff267545),
    healthyTint = Color(0xffeaf4ed),
    warning = Color(0xff83500c),
    warningTint = Color(0xfffcf2df),
    critical = Color(0xffa53630),
    criticalTint = Color(0xfffbedeb);

Duration motionDuration(BuildContext context, int milliseconds) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Duration(milliseconds: milliseconds);

TextStyle font(
  double size, {
  FontWeight w = FontWeight.w500,
  Color c = ink,
  double h = 1.4,
}) => TextStyle(
  fontFamily: 'Pretendard',
  fontFeatures: const [FontFeature.tabularFigures()],
  fontSize: size,
  height: h,
  fontWeight: w,
  color: c,
  letterSpacing: size >= 30
      ? -1.3
      : size >= 18
      ? -.6
      : -.13,
);
String numText(num n) => n
    .toStringAsFixed(0)
    .replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (m) => '${m[1]},');
DateTime kst(dynamic value) {
  final time = value is int
      ? DateTime.fromMillisecondsSinceEpoch(value, isUtc: true)
      : DateTime.parse(value as String).toUtc();
  return time.add(const Duration(hours: 9));
}

String z(int i) => i.toString().padLeft(2, '0');
String dayText(dynamic v) {
  final d = kst(v);
  return '${d.year}.${z(d.month)}.${z(d.day)}';
}

String timeText(dynamic v) {
  if (v == null) return '기록 없음';
  final d = kst(v);
  return '${z(d.month)}.${z(d.day)}  ${z(d.hour)}:${z(d.minute)}';
}

String fullTimeText(dynamic v) =>
    v == null ? '기록 없음' : '${dayText(v)} ${clockText(v)} KST';

String clockText(dynamic v) {
  final d = kst(v);
  return '${z(d.hour)}:${z(d.minute)}';
}

String shortId(String id) => id.length > 16
    ? '${id.substring(0, 8)}…${id.substring(id.length - 4)}'
    : id;
const roleNames = {'parent': '보호자', 'child': '자녀'};
const stateNames = {
  'active': '정상',
  'suspended': '일시정지',
  'pending': '미처리',
  'hidden': '숨김',
  'kept': '게시 유지',
};
const categoryNames = {
  'spam': '광고·홍보',
  'abuse': '부적절한 표현',
  'privacy': '개인정보 노출',
  'other': '기타',
};
String categoryName(dynamic c) => categoryNames[c] ?? '기타';
String errorName(String code) =>
    const {
      'MODEL_ERROR': '모델 응답 실패',
      'MODEL_ERROR_PREVIOUS': '모델 실패 · 이전 결과 유지',
      'REPORT_JOB_FAILED': '리포트 작업 실패',
      'INVALID_REQUEST': '전송 형식 오류',
      'CONSENT_REQUIRED': '수집 동의 필요',
      'UNAUTHENTICATED': '인증 만료',
      'CONFLICT': '중복 데이터 충돌',
      'FORBIDDEN': '접근 권한 없음',
      'INTERNAL_ERROR': '서버 처리 오류',
      'SERVICE_UNAVAILABLE': '서비스 일시 중단',
    }[code] ??
    code;

class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color color;
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(22),
    this.color = white,
  });
  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: color,
      border: Border.all(color: const Color(0xffe4e4e8)),
      borderRadius: BorderRadius.circular(18),
    ),
    child: child,
  );
}

class Tag extends StatelessWidget {
  final String label;
  final Color fg, bg;
  final bool dot;
  const Tag(
    this.label, {
    super.key,
    this.fg = muted,
    this.bg = paper,
    this.dot = false,
  });
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(7),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (dot) ...[
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
        ],
        Flexible(
          child: Text(
            label,
            style: font(11.5, w: FontWeight.w700, c: fg),
          ),
        ),
      ],
    ),
  );
}

Widget stateTag(String s) => switch (s) {
  'pending' => Tag('미처리', fg: warning, bg: warningTint, dot: true),
  'suspended' ||
  'hidden' => Tag(stateNames[s]!, fg: critical, bg: criticalTint, dot: true),
  'active' ||
  'kept' => Tag(stateNames[s]!, fg: healthy, bg: healthyTint, dot: true),
  _ => const Tag('상태 미확인', dot: true),
};

class Glyph extends StatelessWidget {
  final IconData icon;
  final Color fg, bg;
  final double size;
  const Glyph(
    this.icon, {
    super.key,
    this.fg = muted,
    this.bg = paper,
    this.size = 38,
  });
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(size * .31),
    ),
    child: Icon(icon, color: fg, size: size * .53),
  );
}

class Act extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool filled;
  final Color? color;
  const Act(
    this.label, {
    super.key,
    this.icon,
    this.onTap,
    this.filled = false,
    this.color,
  });
  @override
  Widget build(BuildContext context) {
    final fg = filled ? white : color ?? ink;
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        backgroundColor: filled ? (color ?? accent) : white,
        foregroundColor: fg,
        disabledBackgroundColor: track,
        side: BorderSide(
          color: onTap == null
              ? track
              : filled
              ? (color ?? accent)
              : line,
        ),
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 17), const SizedBox(width: 7)],
          Flexible(
            child: Text(
              label,
              style: font(
                13,
                w: FontWeight.w700,
                c: onTap == null ? muted : fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class Pick extends StatelessWidget {
  final String value;
  final Map<String, String> items;
  final ValueChanged<String> onPick;
  final IconData? icon;
  final String? hint;
  const Pick(
    this.value,
    this.items,
    this.onPick, {
    super.key,
    this.icon,
    this.hint,
  });
  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    tooltip: hint ?? '선택',
    initialValue: value,
    onSelected: onPick,
    position: PopupMenuPosition.under,
    color: white,
    itemBuilder: (ctx) => [
      for (final e in items.entries)
        PopupMenuItem(
          value: e.key,
          child: Text(e.value, style: font(13)),
        ),
    ],
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        border: Border.all(color: line),
        color: white,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 16, color: muted),
            const SizedBox(width: 7),
          ],
          Flexible(
            child: Text(
              items[value] ?? value,
              style: font(12.5, w: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 6),
          const Icon(Icons.expand_more, size: 17, color: muted),
        ],
      ),
    ),
  );
}

class SlidingSegments extends StatelessWidget {
  const SlidingSegments(this.labels, this.index, this.onChanged, {super.key});

  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    assert(labels.length >= 2 && index >= 0 && index < labels.length);
    final alignment = Alignment(-1 + 2 * index / (labels.length - 1), 0);
    final duration = motionDuration(context, 240);
    final compact = MediaQuery.sizeOf(context).width < 850;
    final capsule = FractionallySizedBox(
      widthFactor: 1 / labels.length,
      heightFactor: 1,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: white,
          borderRadius: BorderRadius.circular(22),
          boxShadow: const [
            BoxShadow(
              color: Color(0x20000000),
              blurRadius: 3,
              offset: Offset(0, 1),
            ),
          ],
        ),
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: track,
        borderRadius: BorderRadius.circular(26),
      ),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Stack(
          children: [
            Positioned.fill(
              child: duration == Duration.zero
                  ? Align(alignment: alignment, child: capsule)
                  : AnimatedAlign(
                      alignment: alignment,
                      duration: duration,
                      curve: Curves.easeOutCubic,
                      child: capsule,
                    ),
            ),
            Row(
              children: [
                for (var i = 0; i < labels.length; i++)
                  Expanded(
                    child: Semantics(
                      selected: i == index,
                      inMutuallyExclusiveGroup: true,
                      child: TextButton(
                        onPressed: () => onChanged(i),
                        style: TextButton.styleFrom(
                          foregroundColor: ink,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 2,
                            vertical: 5,
                          ),
                          minimumSize: Size(0, compact ? 44 : 32),
                          visualDensity: VisualDensity.standard,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          splashFactory: NoSplash.splashFactory,
                        ),
                        child: Text(
                          labels[i],
                          textAlign: TextAlign.center,
                          style: font(
                            13,
                            c: i == index ? ink : muted,
                            w: i == index ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class BlockTitle extends StatelessWidget {
  final String title;
  final Widget? action;
  const BlockTitle(this.title, {super.key, this.action});
  @override
  Widget build(BuildContext context) {
    final heading = Semantics(
      header: true,
      child: Text(title, style: font(20, w: FontWeight.w700)),
    );
    final control = action;
    if (control == null) return heading;
    if (MediaQuery.sizeOf(context).width < 320 ||
        MediaQuery.textScalerOf(context).scale(13) > 18) {
      return Wrap(
        spacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [heading, control],
      );
    }
    return Row(
      children: [
        Expanded(child: heading),
        control,
      ],
    );
  }
}

class PageTitle extends StatelessWidget {
  final String title, sub;
  final Widget? controls;
  const PageTitle(this.title, this.sub, {super.key, this.controls});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (c, box) {
      final headings = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: font(
                box.maxWidth < 650 ? 34 : 42,
                w: FontWeight.w700,
                h: 1.2,
              ),
            ),
          ),
          const SizedBox(height: 7),
          Text(sub, style: font(13, c: muted)),
        ],
      );
      if (controls == null) return headings;
      if (box.maxWidth < 650 || MediaQuery.textScalerOf(c).scale(13) > 18) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [headings, const SizedBox(height: 14), controls!],
        );
      }
      return Row(
        children: [
          Expanded(child: headings),
          const SizedBox(width: 12),
          controls!,
        ],
      );
    },
  );
}

class TextAction extends StatelessWidget {
  const TextAction(
    this.label,
    this.onTap, {
    super.key,
    this.icon = Icons.chevron_right_rounded,
    this.focusNode,
  });
  final String label;
  final VoidCallback onTap;
  final IconData icon;
  final FocusNode? focusNode;
  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onTap,
    focusNode: focusNode,
    style: TextButton.styleFrom(
      foregroundColor: accent,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      minimumSize: const Size(0, 40),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            label,
            style: font(12.5, w: FontWeight.w700, c: accent),
          ),
        ),
        const SizedBox(width: 5),
        Icon(icon, size: 16),
      ],
    ),
  );
}

class MessageBox extends StatelessWidget {
  final String message;
  final VoidCallback? retry;
  const MessageBox(this.message, {super.key, this.retry});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 12),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          liveRegion: retry != null,
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: font(14, c: muted),
          ),
        ),
        if (retry != null) ...[
          const SizedBox(height: 12),
          Act('다시 시도', icon: Icons.refresh, onTap: retry),
        ],
      ],
    ),
  );
}

Widget waiting() => const Padding(
  padding: EdgeInsets.all(40),
  child: Center(
    child: SizedBox.square(
      dimension: 25,
      child: CircularProgressIndicator(strokeWidth: 2.5, color: healthy),
    ),
  ),
);
String dateHeader(dynamic t) {
  final d = kst(t);
  const week = ['월', '화', '수', '목', '금', '토', '일'];
  return '${d.year}년 ${d.month}월 ${d.day}일 ${week[d.weekday - 1]}요일';
}
