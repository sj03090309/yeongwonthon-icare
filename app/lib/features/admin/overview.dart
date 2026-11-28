import 'package:material_ui/material_ui.dart';

import 'api.dart';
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
  bool busy = true, errorsExpanded = false, daysExpanded = false;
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

  static const sourceLabels = {
    'synthetic': '합성 데이터',
    'live': '실기기 데이터',
    'unknown': '출처 미확인',
  };
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final compact = box.maxWidth < 760, wide = box.maxWidth >= 1000;
      final d = data;
      return ListView(
        key: const PageStorageKey('overview-scroll'),
        padding: EdgeInsets.fromLTRB(
          compact ? 16 : 36,
          compact ? 25 : 37,
          compact ? 16 : 36,
          34,
        ),
        children: [
          PageTitle(
            '운영 현황',
            d == null
                ? '서비스 상태와 커뮤니티 신고'
                : '${dateHeader(d['asOf'])}  ·  ${clockText(d['asOf'])} KST 기준',
            controls: Wrap(
              spacing: 7,
              runSpacing: 5,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Pick(source, sourceLabels, (v) {
                  source = v;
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
                  icon: Icons.date_range_outlined,
                  hint: '집계 기간',
                ),
                IconButton(
                  tooltip: '현황 새로고침',
                  onPressed: busy ? null : load,
                  icon: const Icon(Icons.refresh, size: 20, color: accent),
                ),
              ],
            ),
          ),
          const SizedBox(height: 21),
          if (error != null)
            Panel(child: MessageBox(error!, retry: load))
          else if (d == null)
            waiting()
          else ...[
            _summary(d),
            const SizedBox(height: 18),
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 7, child: _queue(d)),
                  const SizedBox(width: 18),
                  Expanded(flex: 5, child: _activity(d)),
                ],
              )
            else ...[
              _queue(d),
              const SizedBox(height: 14),
              _activity(d),
            ],
            const SizedBox(height: 18),
            _membership(d),
          ],
        ],
      );
    },
  );

  Widget _summary(Json d) => Panel(
    padding: EdgeInsets.zero,
    child: LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 760;
        final padding = EdgeInsets.fromLTRB(
          wide ? 27 : 19,
          18,
          wide ? 27 : 19,
          20,
        );
        final pending = Padding(padding: padding, child: _pending(d));
        final errors = Padding(padding: padding, child: _errors(d));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (wide)
              IntrinsicHeight(
                child: Row(
                  children: [
                    Expanded(flex: 5, child: pending),
                    const VerticalDivider(
                      width: 1,
                      thickness: 1,
                      indent: 23,
                      endIndent: 23,
                    ),
                    Expanded(flex: 7, child: errors),
                  ],
                ),
              )
            else ...[
              pending,
              const Divider(height: 1),
              errors,
            ],
            AnimatedSize(
              duration: motionDuration(context, 240),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: errorsExpanded
                  ? _errorDetails(d, wide)
                  : const SizedBox(width: double.infinity),
            ),
          ],
        );
      },
    ),
  );

  Widget _pending(Json d) {
    final next = records(d['reviewQueue']).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text('검토 대기 신고', style: font(16, w: FontWeight.w600)),
        const SizedBox(height: 4),
        _number(d['pending'], 52),
        const SizedBox(height: 9),
        if (next == null)
          Text('접수된 신고를 모두 확인했습니다.', style: font(13, c: muted))
        else
          Wrap(
            spacing: 14,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Act(
                '가장 오래된 신고 열기',
                filled: true,
                onTap: () => widget.openCases(next['id']),
              ),
              Text(
                '최초 접수  ${timeText(next['createdAt'])}',
                style: font(12, c: muted),
              ),
            ],
          ),
      ],
    );
  }

  Widget _number(int value, double size) => Text.rich(
    TextSpan(
      children: [
        TextSpan(
          text: numText(value),
          style: font(size, w: FontWeight.w600, h: 1.14),
        ),
        TextSpan(
          text: ' 건',
          style: font(size * .35, c: muted),
        ),
      ],
    ),
  );

  Widget _errors(Json d) {
    final attempts = d['attempts'] as int, failures = d['uploadErrors'] as int;
    final transfer = _errorMetric(
      '통계 전송 실패',
      failures,
      attempts == 0
          ? '관측된 전송 시도 없음'
          : '전송 ${numText(attempts)}건 중 ${(100 * failures / attempts).toStringAsFixed(1)}%',
    );
    final report = _errorMetric(
      '리포트 생성 실패',
      d['reportErrors'],
      d['lastReport'] == null
          ? '최근 성공 기록 없음'
          : '최근 성공 ${timeText(d['lastReport'])}',
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('오류 현황', style: font(16, w: FontWeight.w600)),
            ),
            Semantics(
              expanded: errorsExpanded,
              child: TextButton(
                onPressed: () =>
                    setState(() => errorsExpanded = !errorsExpanded),
                style: TextButton.styleFrom(
                  foregroundColor: accent,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      errorsExpanded ? '오류 상세 접기' : '오류 상세 보기',
                      style: font(13, c: accent),
                    ),
                    const SizedBox(width: 3),
                    AnimatedRotation(
                      turns: errorsExpanded ? .5 : 0,
                      duration: motionDuration(context, 210),
                      curve: Curves.easeOutCubic,
                      child: const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 17,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        Text('최근 $days일 · ${sourceLabels[source]}', style: font(12, c: muted)),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: transfer),
            const SizedBox(width: 14),
            Expanded(child: report),
          ],
        ),
        if (d['limited'] > 0)
          Text('분석 요청 제한 ${d['limited']}건', style: font(12, c: warning)),
      ],
    );
  }

  Widget _errorMetric(String title, int count, String note) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: font(13, c: muted, w: FontWeight.w600),
      ),
      _number(count, 35),
      const SizedBox(height: 4),
      Text(note, style: font(12, c: muted)),
    ],
  );

  Widget _errorDetails(Json d, bool wide) {
    final groups = records(d['errorGroups']),
        recent = records(d['recentErrors']);
    final types = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('오류 유형', style: font(14, w: FontWeight.w700)),
        if (groups.isEmpty && d['limited'] == 0)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('기록된 오류가 없습니다.'),
          ),
        if (d['limited'] > 0)
          Text('분석 모델 호출 제한 ${d['limited']}건', style: font(13)),
        for (final g in groups)
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Text(
              "${g['kind'] == 'upload' ? '통계 전송' : '리포트 생성'} · ${errorName(g['code'])}  ${g['n']}건",
              style: font(13),
            ),
          ),
      ],
    );
    final requests = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('최근 요청', style: font(14, w: FontWeight.w700)),
        for (final e in recent)
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(timeText(e['atMs']), style: font(12, c: muted)),
                Text(errorName(e['code']), style: font(13)),
                SelectableText(
                  e['requestId'],
                  semanticsLabel: "요청 ID ${e['requestId']}",
                  style: font(12, c: muted),
                ),
              ],
            ),
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 1),
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: wide ? 27 : 19,
            vertical: 18,
          ),
          child: recent.isEmpty
              ? types
              : wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 5, child: types),
                    Expanded(flex: 7, child: requests),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [types, const SizedBox(height: 16), requests],
                ),
        ),
      ],
    );
  }

  Widget _queue(Json d) {
    final rows = records(d['reviewQueue']);
    return Panel(
      padding: EdgeInsets.zero,
      child: LayoutBuilder(
        builder: (context, box) {
          final narrow = box.maxWidth < 500;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 13, 14, 10),
                child: BlockTitle(
                  '신고 검토함',
                  action: TextAction('전체 보기', () => widget.openCases(null)),
                ),
              ),
              Container(
                color: paper,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '신고 대상',
                        style: font(11.5, c: muted, w: FontWeight.w700),
                      ),
                    ),
                    if (!narrow)
                      SizedBox(
                        width: 106,
                        child: Text(
                          '신고 사유',
                          style: font(11.5, c: muted, w: FontWeight.w700),
                        ),
                      ),
                    Text(
                      '오래된 접수순',
                      style: font(11.5, c: muted, w: FontWeight.w700),
                    ),
                  ],
                ),
              ),
              if (rows.isEmpty) const MessageBox('현재 검토할 신고가 없습니다.'),
              for (final row in rows)
                Semantics(
                  container: true,
                  button: true,
                  excludeSemantics: true,
                  label:
                      '${row['postTitle']} · ${categoryName(row['category'])} · ${timeText(row['createdAt'])}',
                  onTap: () => widget.openCases(row['id']),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => widget.openCases(row['id']),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(18, 12, 17, 12),
                        decoration: const BoxDecoration(
                          border: Border(top: BorderSide(color: line)),
                        ),
                        child: Row(
                          children: [
                            Glyph(
                              row['kind'] == 'post'
                                  ? Icons.article_outlined
                                  : Icons.chat_bubble_outline,
                              size: 33,
                              fg: muted,
                              bg: paper,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    row['postTitle'],
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: font(14, w: FontWeight.w700),
                                  ),
                                  Text(
                                    narrow
                                        ? '${row['kind'] == 'post' ? '게시글' : '댓글'} · ${categoryName(row['category'])}'
                                        : row['kind'] == 'post'
                                        ? '게시글'
                                        : '댓글',
                                    style: font(11.5, c: muted),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            if (!narrow)
                              SizedBox(
                                width: 106,
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Tag(
                                    categoryName(row['category']),
                                    fg: muted,
                                    bg: paper,
                                  ),
                                ),
                              ),
                            Text(
                              timeText(row['createdAt']),
                              style: font(11.5, c: muted),
                            ),
                            const SizedBox(width: 5),
                            const Icon(
                              Icons.chevron_right,
                              size: 15,
                              color: muted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _activity(Json d) {
    final series = records(d['series']);
    final received = (d['attempts'] as int) - (d['uploadErrors'] as int);
    return Panel(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const BlockTitle('서비스 활동'),
          const SizedBox(height: 4),
          Text(
            '최근 $days일 · ${sourceLabels[source]}',
            style: font(12, c: muted),
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _figure('통계 수신', received, '건', accent),
                    Text(
                      '최근 수신  ${timeText(d['lastUpload'])}',
                      style: font(11.5, c: muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _figure('리포트 완료', d['completed'], '건', chartSecondary),
                    Text(
                      '최근 완료  ${timeText(d['lastReport'])}',
                      style: font(11.5, c: muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Trend(series),
          const Divider(height: 25, color: line),
          Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              Text(
                '현재 분석 대기  ${numText(d['reportPending'])}건',
                style: font(12, w: FontWeight.w600),
              ),
              Text(
                '입력 부족  ${numText(d['insufficient'])}건',
                style: font(12, c: muted),
              ),
              Text(
                '생성 제한  ${numText(d['limited'])}건',
                style: font(12, c: muted),
              ),
              Text(
                '규칙 기반 완료  ${numText(d['rules'])}건',
                style: font(12, c: muted),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: TextAction(
              daysExpanded ? '일별 내역 접기' : '일별 내역 보기',
              () => setState(() => daysExpanded = !daysExpanded),
              icon: daysExpanded ? Icons.expand_less : Icons.expand_more,
            ),
          ),
          if (daysExpanded)
            Table(
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              columnWidths: const {0: FlexColumnWidth(1.65)},
              border: const TableBorder(
                horizontalInside: BorderSide(color: line),
              ),
              children: [
                _activityRow(['날짜', '수신', '완료', '오류'], header: true),
                for (final day in series.reversed)
                  _activityRow([
                    dayText(day['day']),
                    numText(day['uploads']),
                    numText(day['reports']),
                    numText(day['errors']),
                  ]),
              ],
            ),
        ],
      ),
    );
  }

  TableRow _activityRow(List<String> cells, {bool header = false}) => TableRow(
    children: [
      for (var i = 0; i < cells.length; i++)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Text(
            cells[i],
            textAlign: i == 0 ? TextAlign.start : TextAlign.end,
            style: font(
              12,
              c: header ? muted : ink,
              w: header ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
    ],
  );

  Widget _figure(String label, int n, String unit, Color color) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: font(12, c: muted, w: FontWeight.w600),
          ),
        ],
      ),
      Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: numText(n),
              style: font(29, h: 1.25, w: FontWeight.w600),
            ),
            TextSpan(
              text: ' $unit',
              style: font(12, c: muted),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _roleLine(String role, int count, int total, Color color) {
    final share = total == 0 ? 0.0 : count / total;
    final percent = total == 0 ? '—' : '${(share * 100).toStringAsFixed(1)}%';
    return Semantics(
      label: '$role ${numText(count)}명, 전체 회원 비율 $percent',
      excludeSemantics: true,
      child: Row(
        children: [
          SizedBox(
            width: 42,
            child: Text(role, style: font(13, w: FontWeight.w700)),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: share,
                minHeight: 7,
                color: color,
                backgroundColor: track,
              ),
            ),
          ),
          const SizedBox(width: 9),
          Text('${numText(count)}명', style: font(13, w: FontWeight.w700)),
          SizedBox(
            width: 55,
            child: Text(
              percent,
              textAlign: TextAlign.end,
              style: font(12, c: muted),
            ),
          ),
        ],
      ),
    );
  }

  Widget _membership(Json d) => Panel(
    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 17),
    child: LayoutBuilder(
      builder: (context, box) {
        final members = d['members'] as int,
            parents = d['parents'] as int,
            children = d['children'] as int;
        final split = Column(
          children: [
            _roleLine('보호자', parents, members, accent),
            const SizedBox(height: 8),
            _roleLine('자녀', children, members, chartSecondary),
          ],
        );
        final count = _figure('전체 회원', members, '명', accent);
        final family = _figure('연결 가족', d['families'], '가족', chartSecondary);
        final action = TextAction('회원 목록 보기', widget.openMembers);
        if (box.maxWidth < 650) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              BlockTitle('회원 현황', action: action),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: count),
                  Expanded(child: family),
                ],
              ),
              const SizedBox(height: 14),
              split,
            ],
          );
        }
        return Row(
          children: [
            Text('회원 현황', style: font(18, w: FontWeight.w800)),
            const SizedBox(width: 30),
            Expanded(flex: 2, child: count),
            Expanded(flex: 3, child: split),
            const SizedBox(width: 32),
            Expanded(flex: 2, child: family),
            action,
          ],
        );
      },
    ),
  );
}
