import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'brand_art.dart';
import 'trend.dart';
import 'ui.dart';

class Overview extends StatefulWidget {
  final ConsoleApi api;
  final bool demo, active;
  final VoidCallback openMembers;
  final ValueChanged<String?> openCases;
  final int version, refresh;
  const Overview({
    super.key,
    required this.api,
    required this.demo,
    required this.active,
    required this.refresh,
    required this.openMembers,
    required this.openCases,
    required this.version,
  });
  @override
  State<Overview> createState() => _OverviewState();
}

class _OverviewState extends State<Overview> {
  Json? data;
  String? error;
  late String source;
  String days = '7';
  bool busy = true;
  int sequence = 0;
  @override
  void initState() {
    super.initState();
    source = widget.demo ? 'synthetic' : 'live';
    if (widget.active) load();
  }

  @override
  void didUpdateWidget(Overview old) {
    super.didUpdateWidget(old);
    if (widget.active &&
        (!old.active ||
            old.refresh != widget.refresh ||
            old.version != widget.version)) {
      load();
    }
  }

  Future<void> load() async {
    final ticket = ++sequence;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.api.call(
        'overview',
        query: {'days': days, 'source': source},
      );
      if (mounted && sequence == ticket) setState(() => data = result);
    } catch (e) {
      if (mounted && sequence == ticket) setState(() => error = e.toString());
    } finally {
      if (mounted && sequence == ticket) setState(() => busy = false);
    }
  }

  void showErrors(Json d) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: white,
        title: Text('운영 오류 상세', style: font(21, w: FontWeight.w800)),
        content: SizedBox(
          width: 490,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '최근 $days일 · ${sourceLabels[source]}',
                  style: font(13, c: muted),
                ),
                const SizedBox(height: 14),
                if (d['limited'] > 0)
                  Text(
                    '분석 모델 호출 제한 ${d['limited']}건',
                    style: font(13, w: FontWeight.w700),
                  ),
                if (records(d['errorGroups']).isEmpty && d['limited'] == 0)
                  const MessageBox('기록된 오류가 없습니다.'),
                for (final g in records(d['errorGroups']))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: Text(
                      '${g['kind'] == 'upload' ? '통계 전송' : '리포트 생성'} · ${errorName(g['code'])}   ${g['n']}건',
                      style: font(13, w: FontWeight.w700),
                    ),
                  ),
                if (records(d['recentErrors']).isNotEmpty) ...[
                  const Divider(),
                  Text('최근 요청', style: font(13, w: FontWeight.w700)),
                ],
                for (final e in records(d['recentErrors']))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: SelectableText(
                      '${timeText(e['atMs'])}   ${errorName(e['code'])}\n${e['requestId']}',
                      style: font(12, c: muted),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [Act('닫기', onTap: () => Navigator.pop(context))],
      ),
    );
  }

  static const sourceLabels = {
    'synthetic': '합성 데이터',
    'live': '실기기 데이터',
    'unknown': '출처 미확인',
  };
  Widget _link(String label, VoidCallback fn) => TextButton(
    onPressed: fn,
    style: TextButton.styleFrom(
      foregroundColor: green,
      padding: const EdgeInsets.symmetric(horizontal: 5),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: font(12, c: green, w: FontWeight.w700),
        ),
        const Icon(Icons.chevron_right, size: 16),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final pad = box.maxWidth < 650 ? 17.0 : 32.0,
          width = box.maxWidth - pad * 2;
      final d = data;
      return ListView(
        padding: EdgeInsets.fromLTRB(pad, 27, pad, 32),
        children: [
          PageTitle(
            '운영 현황',
            d == null ? '서비스 운영 상태를 확인하세요.' : dateHeader(d['asOf']),
            controls: Wrap(
              spacing: 8,
              runSpacing: 5,
              children: [
                Pick(source, sourceLabels, (value) {
                  source = value;
                  data = null;
                  load();
                }, hint: '데이터 출처'),
                Pick(
                  days,
                  const {'7': '최근 7일', '14': '최근 14일', '30': '최근 30일'},
                  (v) {
                    days = v;
                    data = null;
                    load();
                  },
                  icon: Icons.calendar_today_outlined,
                  hint: '집계 기간',
                ),
                IconButton.filledTonal(
                  tooltip: '현황 새로고침',
                  onPressed: busy ? null : load,
                  style: IconButton.styleFrom(
                    backgroundColor: white,
                    foregroundColor: ink,
                    side: const BorderSide(color: line),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9),
                    ),
                  ),
                  icon: const Icon(Icons.refresh, size: 19),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          if (error != null)
            Panel(child: MessageBox(error!, retry: load))
          else if (d == null)
            waiting()
          else ...[
            if (width >= 730)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 16, child: _queue(d)),
                  const SizedBox(width: 16),
                  Expanded(flex: 9, child: _health(d)),
                ],
              )
            else ...[
              _queue(d),
              const SizedBox(height: 12),
              _health(d),
            ],
            const SizedBox(height: 22),
            LayoutBuilder(
              builder: (context, space) {
                final cols = space.maxWidth >= 780
                    ? 4
                    : space.maxWidth >= 340
                    ? 2
                    : 1;
                final n = (space.maxWidth - 12 * (cols - 1)) / cols;
                final cards = [
                  _metric(
                    '전체 회원',
                    numText(d['members']),
                    '명',
                    '보호자 ${d['parents']} · 자녀 ${d['children']}',
                    Icons.people_alt_outlined,
                    green,
                    mint,
                    widget.openMembers,
                  ),
                  _metric(
                    '연결 가족',
                    numText(d['families']),
                    '가족',
                    '보호자와 자녀 연결 완료',
                    Icons.cottage_outlined,
                    gold,
                    butter,
                    null,
                  ),
                  _metric(
                    '통계 수신',
                    numText(d['attempts'] - d['uploadErrors']),
                    '건',
                    '전체 전송 시도 ${numText(d['attempts'])}건',
                    Icons.sync_alt,
                    blue,
                    sky,
                    null,
                  ),
                  _metric(
                    '리포트 완료',
                    numText(d['completed']),
                    '건',
                    '입력 부족 ${d['insufficient']} · 대기 ${d['reportPending']}',
                    Icons.description_outlined,
                    const Color(0xff736185),
                    const Color(0xffeeeaf3),
                    null,
                  ),
                ];
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final card in cards) SizedBox(width: n, child: card),
                  ],
                );
              },
            ),
            const SizedBox(height: 18),
            if (width >= 880)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 15, child: _trend(d)),
                  const SizedBox(width: 16),
                  Expanded(flex: 11, child: _recent(d)),
                ],
              )
            else ...[
              _trend(d),
              const SizedBox(height: 15),
              _recent(d),
            ],
            const SizedBox(height: 15),
            Text(
              '집계 기준 ${timeText(d['asOf'])} KST',
              style: font(11, c: muted),
              textAlign: TextAlign.right,
            ),
          ],
        ],
      );
    },
  );
  Widget _queue(Json d) => Container(
    height: 184,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: pine,
      borderRadius: BorderRadius.circular(17),
    ),
    child: LayoutBuilder(
      builder: (context, box) {
        final draw = box.maxWidth >= 330;
        return Stack(
          children: [
            if (draw)
              Positioned(
                top: 12,
                right: box.maxWidth < 460 ? -12 : 8,
                bottom: 8,
                width: box.maxWidth < 460 ? 122 : 171,
                child: const QueueArt(),
              ),
            Positioned.fill(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  22,
                  18,
                  draw ? (box.maxWidth < 460 ? 96 : 144) : 17,
                  16,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.outlined_flag,
                          color: Color(0xffe7cc82),
                          size: 17,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '신고 대기',
                          style: font(
                            12.5,
                            c: const Color(0xffe7eede),
                            w: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.end,
                      spacing: 7,
                      children: [
                        Text(
                          '${d['pending']}건',
                          style: font(
                            34,
                            c: white,
                            w: FontWeight.w800,
                            h: 1.05,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 1),
                          child: Text(
                            '검토 대기 중',
                            style: font(
                              15,
                              c: const Color(0xffebf2eb),
                              w: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      d['oldestPending'] == null
                          ? '대기 중인 신고가 없습니다.'
                          : '최초 접수  ${timeText(d['oldestPending'])}',
                      style: font(11.5, c: const Color(0xffd2dfd5)),
                    ),
                    OutlinedButton(
                      onPressed: () => widget.openCases(null),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: const Color(0xffecf4e9),
                        foregroundColor: pine,
                        side: BorderSide.none,
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '신고 검토하기',
                            style: font(12.5, c: pine, w: FontWeight.w800),
                          ),
                          const SizedBox(width: 6),
                          const Icon(Icons.arrow_forward, size: 15),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
  Widget _health(Json d) => SizedBox(
    height: 184,
    child: Panel(
      padding: const EdgeInsets.fromLTRB(18, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          BlockTitle('오류 현황', action: _link('상세', () => showErrors(d))),
          _errorRow(
            '통계 전송 실패',
            d['uploadErrors'],
            d['attempts'] == 0
                ? '관측 없음'
                : '실패율 ${(100 * d['uploadErrors'] / d['attempts']).toStringAsFixed(1)}%',
            Icons.sync_problem_outlined,
          ),
          const Divider(height: 12, color: line),
          _errorRow(
            '리포트 생성 실패',
            d['reportErrors'],
            d['lastReport'] == null
                ? '최근 성공 없음'
                : '최근 성공 ${timeText(d['lastReport'])}',
            Icons.article_outlined,
          ),
        ],
      ),
    ),
  );
  Widget _errorRow(String text, int n, String sub, IconData icon) => Row(
    children: [
      Glyph(
        icon,
        size: 33,
        fg: n == 0 ? green : clay,
        bg: n == 0 ? mint : blush,
      ),
      const SizedBox(width: 9),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(text, style: font(13, w: FontWeight.w700)),
            Text(sub, style: font(10.5, c: muted)),
          ],
        ),
      ),
      Text('${numText(n)}건', style: font(16, w: FontWeight.w800)),
    ],
  );
  Widget _metric(
    String title,
    String value,
    String unit,
    String sub,
    IconData icon,
    Color fg,
    Color bg,
    VoidCallback? fn,
  ) {
    final inner = Panel(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Glyph(icon, fg: fg, bg: bg, size: 30),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: font(12.5, c: muted, w: FontWeight.w700),
                ),
              ),
              if (fn != null)
                const Icon(Icons.chevron_right, size: 15, color: muted),
            ],
          ),
          const SizedBox(height: 10),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: value,
                  style: font(28, w: FontWeight.w800, h: 1.1),
                ),
                TextSpan(
                  text: ' $unit',
                  style: font(13, c: muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(sub, style: font(11, c: muted)),
        ],
      ),
    );
    return Semantics(
      container: true,
      button: fn != null,
      excludeSemantics: true,
      label: '$title $value$unit. $sub',
      onTap: fn,
      child: fn == null
          ? inner
          : InkWell(
              onTap: fn,
              borderRadius: BorderRadius.circular(16),
              child: inner,
            ),
    );
  }

  Widget _trend(Json d) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const BlockTitle('서비스 활동 추이'),
        const SizedBox(height: 15),
        Trend(records(d['series'])),
        const SizedBox(height: 6),
        Text(
          '최근 수신 ${timeText(d['lastUpload'])}   ·   규칙 기반 완료 ${d['rules']}건',
          style: font(11, c: muted),
        ),
      ],
    ),
  );
  Widget _recent(Json d) => Panel(
    padding: const EdgeInsets.fromLTRB(19, 15, 17, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        BlockTitle(
          '최근 미처리 신고',
          action: _link('전체 보기', () => widget.openCases(null)),
        ),
        if (records(d['recentReports']).isEmpty)
          const MessageBox('미처리 신고가 없습니다.'),
        for (final r in records(d['recentReports']))
          InkWell(
            onTap: () => widget.openCases(r['id']),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: line)),
              ),
              child: Row(
                children: [
                  Glyph(
                    r['kind'] == 'post'
                        ? Icons.subject
                        : Icons.chat_bubble_outline,
                    size: 31,
                    fg: muted,
                    bg: paper,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r['postTitle'],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: font(12.5, w: FontWeight.w700),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${categoryName(r['category'])} · ${timeText(r['createdAt'])}',
                          style: font(10.5, c: muted),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, size: 15, color: muted),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}
