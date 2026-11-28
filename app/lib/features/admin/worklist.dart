import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'ui.dart';

class Worklist extends StatefulWidget {
  final ConsoleApi api;
  final bool members, active;
  final int version, pendingQueue, refresh;
  final String? selection;
  final ValueChanged<String?> select;
  final VoidCallback changed;
  const Worklist({
    super.key,
    required this.api,
    required this.members,
    required this.active,
    required this.refresh,
    required this.version,
    this.pendingQueue = 0,
    required this.selection,
    required this.select,
    required this.changed,
  });
  @override
  State<Worklist> createState() => _WorklistState();
}

class _WorklistState extends State<Worklist> {
  final search = TextEditingController();
  Timer? debounce;
  late String status;
  String kind = '', q = '';
  int offset = 0, queryVersion = 0, detailVersion = 0;
  Json? list, detail;
  String? listError, detailError;
  bool busy = false, detailBusy = false, mutating = false;
  bool get members => widget.members;
  String get endpoint => members ? 'users' : 'moderation';
  @override
  void initState() {
    super.initState();
    status = members ? '' : 'pending';
    if (widget.active) {
      fetchList();
      fetchDetail();
    }
  }

  @override
  void didUpdateWidget(Worklist old) {
    super.didUpdateWidget(old);
    if (!widget.active) return;
    if (old.pendingQueue != widget.pendingQueue) {
      status = 'pending';
      kind = '';
      offset = 0;
    }
    if (!old.active ||
        old.refresh != widget.refresh ||
        old.version != widget.version ||
        old.pendingQueue != widget.pendingQueue) {
      fetchList();
    }
    if (!old.active ||
        old.selection != widget.selection ||
        old.version != widget.version) {
      fetchDetail();
    }
  }

  @override
  void dispose() {
    debounce?.cancel();
    search.dispose();
    super.dispose();
  }

  Future<void> fetchList() async {
    final v = ++queryVersion;
    setState(() {
      busy = true;
      listError = null;
    });
    try {
      final result = await widget.api.call(
        endpoint,
        query: {
          'status': status,
          if (members) 'role': kind,
          if (!members) 'kind': kind,
          if (members) 'q': q,
          'offset': '$offset',
        },
      );
      if (!mounted || queryVersion != v) return;
      if (offset > 0 && (result['total'] as int) <= offset) {
        offset = ((result['total'] as int) - 1).clamp(0, offset) ~/ 15 * 15;
        await fetchList();
        return;
      }
      setState(() => list = result);
    } catch (e) {
      if (mounted && queryVersion == v) {
        setState(() => listError = e.toString());
      }
    } finally {
      if (mounted && queryVersion == v) setState(() => busy = false);
    }
  }

  Future<void> fetchDetail() async {
    final id = widget.selection, v = ++detailVersion;
    setState(() {
      detail = null;
      detailError = null;
      detailBusy = id != null;
    });
    if (id == null) return;
    try {
      final data = await widget.api.call(
        '$endpoint/${Uri.encodeComponent(id)}',
      );
      if (mounted && detailVersion == v) setState(() => detail = data);
    } catch (e) {
      if (mounted && detailVersion == v) {
        setState(() => detailError = e.toString());
      }
    } finally {
      if (mounted && detailVersion == v) setState(() => detailBusy = false);
    }
  }

  void applyFilter() {
    offset = 0;
    if (!widget.active) return;
    widget.select(null);
    fetchList();
  }

  Future<void> act(String action) async {
    final d = detail;
    if (d == null || mutating) return;
    final name = {
      'active': '계정 복구',
      'suspended': '계정 일시정지',
      'kept': '게시 유지',
      'hidden': '콘텐츠 숨김',
    }[action]!;
    final isMember = members, api = widget.api;
    final path =
        "$endpoint/${Uri.encodeComponent(d['id'])}/${isMember ? 'status' : 'decision'}";
    var attempted = false, saved = false;
    setState(() => mutating = true);
    try {
      await showDialog<void>(
        context: context,
        animationStyle: MediaQuery.disableAnimationsOf(context)
            ? AnimationStyle.noAnimation
            : null,
        builder: (_) => ReasonDialog(
          name: name,
          target: isMember ? shortId(d['id']) : d['postTitle'],
          description: switch (action) {
            'suspended' => '기존 Android 로그인 세션이 만료됩니다.',
            'active' => '새 로그인부터 일반 이용이 가능합니다.',
            'hidden' => 'Android 커뮤니티 목록과 상세에 숨김을 반영합니다.',
            _ => '콘텐츠를 계속 표시하고 신고를 처리 완료합니다.',
          },
          risk: action == 'hidden' || action == 'suspended',
          onSave: (reason) async {
            attempted = true;
            await api.call(
              path,
              method: isMember ? 'PATCH' : 'POST',
              body: {
                if (isMember) 'status': action,
                if (isMember) 'expectedRevision': d['revision'],
                if (!isMember) 'decision': action,
                'reason': reason,
              },
            );
            saved = true;
            if (mounted) widget.changed();
          },
        ),
      );
    } finally {
      if (mounted) {
        setState(() => mutating = false);
        if (attempted && !saved && widget.active) {
          fetchDetail();
          fetchList();
        }
      }
    }
  }

  Future<void> nextPending() async {
    final previous = widget.selection;
    try {
      final queue = await widget.api.call(
        'moderation',
        query: {'status': 'pending', 'offset': '0'},
      );
      if (!mounted || !widget.active || widget.selection != previous) return;
      final rows = records(queue['items']);
      setState(() {
        status = 'pending';
        kind = '';
        offset = 0;
        list = queue;
        listError = null;
        queryVersion++;
        busy = false;
      });
      widget.select(rows.firstOrNull?['id']);
      if (rows.isEmpty) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('대기 중인 신고를 모두 확인했습니다.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  void resetFilters() {
    debounce?.cancel();
    search.clear();
    q = '';
    kind = '';
    status = members ? '' : 'pending';
    applyFilter();
  }

  Widget _filters(BoxConstraints box) {
    final states = members
        ? const {'': '전체', 'active': '정상', 'suspended': '일시정지'}
        : const {'pending': '미처리', 'hidden': '숨김', 'kept': '게시 유지', '': '전체'};
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: members ? 245 : 290,
            child: SlidingSegments(
              states.values.toList(),
              states.keys.toList().indexOf(status),
              (index) {
                final next = states.keys.elementAt(index);
                if (status == next) return;
                status = next;
                applyFilter();
              },
            ),
          ),
          const SizedBox(height: 13),
          Wrap(
            spacing: 8,
            runSpacing: 7,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (members)
                SizedBox(
                  width: (box.maxWidth - 36).clamp(0.0, 280.0),
                  child: TextField(
                    controller: search,
                    style: font(13),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: '지원용 계정 ID 검색',
                      prefixIcon: const Icon(Icons.search, size: 18),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: const BorderSide(color: line),
                      ),
                    ),
                    onChanged: (value) {
                      debounce?.cancel();
                      debounce = Timer(const Duration(milliseconds: 230), () {
                        q = value.trim();
                        applyFilter();
                      });
                    },
                    onSubmitted: (value) {
                      debounce?.cancel();
                      q = value.trim();
                      applyFilter();
                    },
                  ),
                ),
              Pick(
                kind,
                members
                    ? const {'': '모든 역할', 'parent': '보호자', 'child': '자녀'}
                    : const {'': '모든 유형', 'post': '게시글', 'comment': '댓글'},
                (value) {
                  kind = value;
                  applyFilter();
                },
                icon: Icons.tune_rounded,
                hint: members ? '역할 필터' : '콘텐츠 유형 필터',
              ),
              if (!members)
                Text(
                  status == 'pending' ? '오래된 접수순' : '최근 접수순',
                  style: font(12, c: muted),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final compact = box.maxWidth < 760,
          wide = box.maxWidth >= 990,
          selected = widget.selection != null,
          detailOnly = selected && !wide;
      return ListView(
        key: PageStorageKey(
          detailOnly
              ? '$endpoint-detail-${widget.selection}'
              : '$endpoint-list',
        ),
        padding: EdgeInsets.fromLTRB(
          compact ? 16 : 36,
          compact ? 25 : 37,
          compact ? 16 : 36,
          35,
        ),
        children: [
          PageTitle(
            members ? '회원 관리' : '신고 처리',
            members
                ? '지원용 ID로 회원의 계정 상태와 조치 이력을 확인합니다.'
                : '커뮤니티 글과 댓글의 신고를 접수 순서대로 검토합니다.',
            controls: Act(
              '새로고침',
              icon: Icons.refresh,
              onTap: busy
                  ? null
                  : () {
                      fetchList();
                      fetchDetail();
                    },
            ),
          ),
          const SizedBox(height: 20),
          if (detailOnly)
            _details()
          else if (selected)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 6, child: _list()),
                const SizedBox(width: 16),
                Expanded(flex: 4, child: _details()),
              ],
            )
          else
            _list(),
        ],
      );
    },
  );

  Widget _list() {
    final items = list == null ? <Json>[] : records(list!['items']);
    final total = list?['total'] as int? ?? 0;
    return Panel(
      padding: EdgeInsets.zero,
      child: LayoutBuilder(
        builder: (context, box) {
          final roomy = box.maxWidth >= 690;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 17, 18, 14),
                child: Row(
                  children: [
                    Text(
                      members ? '회원 목록' : '신고 목록',
                      style: font(18, w: FontWeight.w800),
                    ),
                    const SizedBox(width: 9),
                    Text(
                      members ? '${numText(total)}명' : '${numText(total)}건',
                      style: font(13, c: muted),
                    ),
                  ],
                ),
              ),
              _filters(box),
              if (busy)
                const LinearProgressIndicator(
                  minHeight: 2,
                  color: accent,
                  backgroundColor: track,
                ),
              Container(
                color: paper,
                padding: const EdgeInsets.symmetric(
                  vertical: 10,
                  horizontal: 18,
                ),
                child: Row(
                  children: [
                    Expanded(
                      flex: 6,
                      child: Text(
                        members ? '지원용 계정 ID' : '신고 대상',
                        style: font(12, c: muted, w: FontWeight.w700),
                      ),
                    ),
                    if (roomy)
                      Expanded(
                        flex: 3,
                        child: Text(
                          members ? '역할' : '접수 시각',
                          style: font(12, c: muted, w: FontWeight.w700),
                        ),
                      ),
                    SizedBox(
                      width: 84,
                      child: Text(
                        '상태',
                        style: font(12, c: muted, w: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(width: 16),
                  ],
                ),
              ),
              if (listError != null)
                Center(child: MessageBox(listError!, retry: fetchList))
              else if (list == null)
                waiting()
              else if (items.isEmpty)
                Center(
                  child: Column(
                    children: [
                      MessageBox(
                        !members && status == 'pending' && kind.isEmpty
                            ? '대기 중인 신고가 없습니다.'
                            : '조건에 맞는 항목이 없습니다.',
                      ),
                      if (kind.isNotEmpty ||
                          q.isNotEmpty ||
                          (members ? status.isNotEmpty : status != 'pending'))
                        TextAction('필터 초기화', resetFilters, icon: Icons.refresh),
                    ],
                  ),
                )
              else
                for (final row in items)
                  Semantics(
                    container: true,
                    button: true,
                    excludeSemantics: true,
                    label: members
                        ? '${shortId(row['id'])} · ${roleNames[row['role']]} · ${stateNames[row['status']]}'
                        : '${row['postTitle']} · ${categoryName(row['category'])} · ${stateNames[row['status']]}',
                    onTap: () => widget.select(row['id']),
                    child: Material(
                      color: row['id'] == widget.selection ? accentTint : white,
                      child: InkWell(
                        onTap: () => widget.select(row['id']),
                        child: Container(
                          decoration: const BoxDecoration(
                            border: Border(bottom: BorderSide(color: line)),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 13,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                flex: 6,
                                child: Row(
                                  children: [
                                    if (box.maxWidth >= 410) ...[
                                      Glyph(
                                        members
                                            ? (row['role'] == 'parent'
                                                  ? Icons.person_outline
                                                  : Icons.face_outlined)
                                            : (row['kind'] == 'post'
                                                  ? Icons.article_outlined
                                                  : Icons.chat_bubble_outline),
                                        size: 33,
                                        fg: muted,
                                        bg: paper,
                                      ),
                                      const SizedBox(width: 10),
                                    ],
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            members
                                                ? shortId(row['id'])
                                                : row['postTitle'],
                                            style: font(
                                              13.5,
                                              w: FontWeight.w700,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          Text(
                                            members
                                                ? '${roomy ? '' : '${roleNames[row['role']]} · '}${dayText(row['createdAt'])} 가입'
                                                : '${row['kind'] == 'post' ? '게시글' : '댓글'} · ${categoryName(row['category'])}',
                                            style: font(11, c: muted),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (roomy)
                                Expanded(
                                  flex: 3,
                                  child: Text(
                                    members
                                        ? roleNames[row['role']]!
                                        : timeText(row['createdAt']),
                                    style: font(12, c: muted),
                                  ),
                                ),
                              SizedBox(
                                width: 84,
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: stateTag(row['status']),
                                ),
                              ),
                              const Icon(
                                Icons.chevron_right,
                                size: 16,
                                color: muted,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        total == 0
                            ? '0건'
                            : '${offset + 1}–${offset + items.length} / ${numText(total)}건',
                        style: font(12, c: muted),
                      ),
                    ),
                    IconButton(
                      tooltip: '이전 페이지',
                      onPressed: busy || offset == 0
                          ? null
                          : () {
                              offset -= 15;
                              fetchList();
                            },
                      icon: const Icon(Icons.chevron_left),
                    ),
                    IconButton(
                      tooltip: '다음 페이지',
                      onPressed: busy || offset + items.length >= total
                          ? null
                          : () {
                              offset += 15;
                              fetchList();
                            },
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _details() {
    final d = detail;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BlockTitle(
            members ? '회원 상세' : '신고 상세',
            action: TextAction(
              '목록으로',
              () => widget.select(null),
              icon: Icons.arrow_back_rounded,
            ),
          ),
          if (detailBusy)
            waiting()
          else if (detailError != null)
            MessageBox(detailError!, retry: fetchDetail)
          else if (d != null) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 7,
              children: [
                stateTag(d['status']),
                if (!members && d['source'] == 'synthetic')
                  const Tag('합성 데이터', fg: muted, bg: paper),
              ],
            ),
            const SizedBox(height: 16),
            if (members) ...[
              Text(shortId(d['id']), style: font(23, w: FontWeight.w800)),
              const SizedBox(height: 6),
              Text(
                '${roleNames[d['role']]}   ·   ${dayText(d['createdAt'])} 가입',
                style: font(13, c: muted),
              ),
              const SizedBox(height: 16),
              SelectableText(d['id'], style: font(12, c: muted)),
              const SizedBox(height: 8),
              Act(
                '지원 ID 복사',
                icon: Icons.copy_outlined,
                onTap: () async {
                  await Clipboard.setData(ClipboardData(text: d['id']));
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('지원 ID를 복사했습니다.')),
                    );
                  }
                },
              ),
              const Divider(height: 30, color: line),
              Act(
                d['status'] == 'active' ? '계정 일시정지' : '계정 복구',
                icon: d['status'] == 'active'
                    ? Icons.pause_circle_outline
                    : Icons.restart_alt,
                filled: true,
                color: d['status'] == 'active' ? critical : accent,
                onTap: mutating
                    ? null
                    : () =>
                          act(d['status'] == 'active' ? 'suspended' : 'active'),
              ),
            ] else ...[
              Text(d['postTitle'], style: font(21, w: FontWeight.w800)),
              const SizedBox(height: 6),
              Text(
                '${d['kind'] == 'post' ? '게시글' : '댓글'} · ${timeText(d['createdAt'])} 접수',
                style: font(12, c: muted),
              ),
              const SizedBox(height: 18),
              _field('신고 사유', categoryName(d['category'])),
              Text(d['reason'], style: font(13)),
              const SizedBox(height: 15),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: paper,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: _field('신고된 원문', d['body']),
              ),
              const SizedBox(height: 17),
              if (d['status'] == 'pending')
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Act(
                      '콘텐츠 숨김',
                      filled: true,
                      icon: Icons.visibility_off_outlined,
                      onTap: mutating ? null : () => act('hidden'),
                    ),
                    Act(
                      '게시 유지',
                      icon: Icons.check,
                      onTap: mutating ? null : () => act('kept'),
                    ),
                  ],
                ),
            ],
            if (!members && d['status'] != 'pending') ...[
              const SizedBox(height: 14),
              Act(
                '다음 미처리 신고',
                icon: Icons.arrow_forward_rounded,
                filled: true,
                onTap: nextPending,
              ),
            ],
            const Divider(height: 32, color: line),
            Text('처리 이력', style: font(15, w: FontWeight.w800)),
            const SizedBox(height: 9),
            if (records(d['history']).isEmpty)
              Text('아직 기록된 조치가 없습니다.', style: font(12, c: muted)),
            for (final h in records(d['history']))
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${stateNames[h['action']]} · ${timeText(h['atMs'])}',
                      style: font(12, w: FontWeight.w700),
                    ),
                    Text(h['reason'], style: font(13)),
                    Text(h['operator'], style: font(11, c: muted)),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _field(String label, String text) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: font(11.5, c: muted, w: FontWeight.w700),
      ),
      const SizedBox(height: 4),
      SelectableText(text, style: font(14)),
    ],
  );
}

class ReasonDialog extends StatefulWidget {
  final String name, description, target;
  final bool risk;
  final Future<void> Function(String reason) onSave;
  const ReasonDialog({
    super.key,
    required this.name,
    required this.target,
    required this.description,
    required this.risk,
    required this.onSave,
  });
  @override
  State<ReasonDialog> createState() => _ReasonDialogState();
}

enum _SavePhase { editing, saving, saved }

class _ReasonDialogState extends State<ReasonDialog> {
  String reason = '';
  String? error;
  bool needsRefresh = false;
  var phase = _SavePhase.editing;
  Timer? dismiss;

  @override
  void dispose() {
    dismiss?.cancel();
    super.dispose();
  }

  Future<void> save() async {
    if (phase != _SavePhase.editing || reason.isEmpty || needsRefresh) return;
    setState(() {
      phase = _SavePhase.saving;
      error = null;
    });
    try {
      await widget.onSave(reason);
    } catch (e) {
      if (mounted) {
        setState(() {
          phase = _SavePhase.editing;
          error = e.toString();
          needsRefresh =
              e is ApiFailure && (e.status == 404 || e.status == 409);
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() => phase = _SavePhase.saved);
    dismiss = Timer(const Duration(milliseconds: 800), () {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final saving = phase == _SavePhase.saving,
        saved = phase == _SavePhase.saved;
    final enabled = reason.isNotEmpty && !needsRefresh && !saving;
    final color = saved
        ? healthy
        : widget.risk
        ? critical
        : accent;
    final label = saving
        ? '저장 중'
        : saved
        ? '저장 완료'
        : widget.name;
    final reduced = MediaQuery.disableAnimationsOf(context);
    return PopScope(
      canPop: !saving,
      child: AlertDialog(
        backgroundColor: white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        scrollable: true,
        title: Text(widget.name, style: font(23, w: FontWeight.w700)),
        content: SizedBox(
          width: 375,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.target, style: font(16, w: FontWeight.w600)),
              const SizedBox(height: 6),
              Text(widget.description, style: font(14, c: muted)),
              const SizedBox(height: 17),
              TextField(
                autofocus: true,
                readOnly: phase != _SavePhase.editing || needsRefresh,
                minLines: 2,
                maxLines: 4,
                maxLength: 500,
                decoration: const InputDecoration(
                  labelText: '처리 사유',
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) => setState(() => reason = v.trim()),
              ),
              if (error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(error!, style: font(13, c: critical)),
                ),
            ],
          ),
        ),
        actions: [
          if (!saved)
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(context),
              child: Text(
                needsRefresh ? '닫기' : '취소',
                style: font(14, c: muted),
              ),
            ),
          if (!needsRefresh)
            FilledButton(
              onPressed: !enabled
                  ? null
                  : saved
                  ? () => Navigator.pop(context)
                  : save,
              style: FilledButton.styleFrom(
                backgroundColor: color,
                disabledBackgroundColor: saving ? color : track,
                disabledForegroundColor: saving ? white : muted,
                foregroundColor: white,
                minimumSize: const Size(100, 42),
              ),
              child: Semantics(
                liveRegion: true,
                label: label,
                excludeSemantics: true,
                child: AnimatedSwitcher(
                  duration: motionDuration(context, 150),
                  child: Row(
                    key: ValueKey(phase),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (saving || saved) ...[
                        if (saving && !reduced)
                          const SizedBox.square(
                            dimension: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: white,
                            ),
                          )
                        else
                          Icon(
                            saved ? Icons.check_rounded : Icons.more_horiz,
                            size: 17,
                          ),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        label,
                        style: font(
                          13,
                          w: FontWeight.w600,
                          c: enabled || saving ? white : muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
