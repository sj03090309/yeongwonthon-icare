import 'dart:math';

import 'store.dart';

enum ConsoleMode { live, local, demo }

Store openConsoleStore(String path, String schema, ConsoleMode mode) =>
    Store(path, schema, initialize: (store) => _configureDataMode(store, mode));

void configureDataMode(Store s, ConsoleMode mode) =>
    s.transaction(() => _configureDataMode(s, mode));

void _configureDataMode(Store s, ConsoleMode mode) {
  s.db.execute(
    'CREATE TABLE IF NOT EXISTS console_mode(mode TEXT PRIMARY KEY)',
  );
  final modes = s.rows('SELECT mode FROM console_mode');
  final expected = mode.name;
  if (modes.isNotEmpty) {
    if (modes.single['mode'] != expected)
      throw StateError('운영·로컬·시연 모드별로 전용 DB를 지정해 주세요.');
    return;
  }
  if (mode != ConsoleMode.live &&
      s.count(
            '''SELECT
        EXISTS(SELECT 1 FROM users) OR EXISTS(SELECT 1 FROM families) OR
        EXISTS(SELECT 1 FROM ops_events) OR EXISTS(SELECT 1 FROM moderation_reports) OR
        EXISTS(SELECT 1 FROM community_items WHERE id NOT IN ('demo-conversation','demo-routine')) OR
        EXISTS(SELECT 1 FROM admin_actions) OR EXISTS(SELECT 1 FROM admin_sessions) OR
        EXISTS(SELECT 1 FROM admin_login_attempts) OR EXISTS(SELECT 1 FROM admin_totp_counters)''',
          ) !=
          0) {
    throw StateError('로컬이나 시연 모드를 처음 시작할 때는 비어 있는 전용 DB가 필요합니다.');
  }
  s.db.execute('INSERT INTO console_mode VALUES(?)', [expected]);
  if (mode == ConsoleMode.demo) _seed(s);
}

void _seed(Store s) {
  final now = DateTime.now().toUtc(), ms = now.millisecondsSinceEpoch;
  final dayStart =
      ((ms + Store.kstMs) ~/ Store.dayMs) * Store.dayMs - Store.kstMs;
  final rng = Random(20261129);
  final db = s.db;
  String memberId(int n) => 'IC-${(10000 + n).toString()}';
  for (var n = 1; n <= 148; n++) {
    final time = now.subtract(Duration(days: n ~/ 3, hours: n % 3, minutes: n));
    db.execute('INSERT INTO users(id,role,created_at) VALUES(?,?,?)', [
      memberId(n),
      n <= 82 ? 'parent' : 'child',
      time.toIso8601String(),
    ]);
  }
  for (var n = 1; n <= 62; n++) {
    final id = 'demo-family-$n';
    db.execute('INSERT INTO families(id,created_at) VALUES(?,?)', [
      id,
      now.toIso8601String(),
    ]);
    for (final u in [n, 82 + n]) {
      db.execute(
        'INSERT INTO family_members(family_id,user_id,role) VALUES(?,?,?)',
        [id, memberId(u), u <= 82 ? 'parent' : 'child'],
      );
    }
  }
  const items = [
    [
      '학습지 무료 체험 링크 공유합니다',
      '외부 홍보 링크를 반복해서 올린 글입니다.',
      'spam',
      '광고 링크가 여러 게시글에 반복돼요.',
    ],
    [
      '아이와 정한 주말 게임 약속',
      '대화를 나눈 다른 보호자를 비난하는 표현이 있습니다.',
      'abuse',
      '다른 이용자를 비난하는 내용이 있어요.',
    ],
    [
      '우리 동네 체험 수업 후기',
      '학부모 연락처가 노출된 것으로 보이는 예시 글입니다.',
      'privacy',
      '개인 연락처를 지워 주세요.',
    ],
    [
      '초등 저학년 독서 모임 모집',
      '서로 책을 추천하고 모임 시간을 정하는 안내입니다.',
      'other',
      '커뮤니티 주제에 맞는지 확인해 주세요.',
    ],
    ['방과 후 수업 추천 이벤트', '수업 할인 혜택을 여러 차례 소개한 글입니다.', 'spam', '이벤트 홍보가 반복돼요.'],
    [
      '게임 시간을 줄인 대화 방법',
      '생활 습관을 논의하는 글에 올라온 예시 댓글입니다.',
      'abuse',
      '댓글 표현을 검토해 주세요.',
    ],
    [
      '가족 체험 사진 공유',
      '사진 설명에 다른 가족에 대한 정보가 있는 예시입니다.',
      'privacy',
      '개인정보 공개가 우려됩니다.',
    ],
    ['학습 앱 할인 소식', '유료 앱 할인 행사를 안내하는 예시입니다.', 'spam', '상업성 게시글로 보입니다.'],
    [
      '아이와 함께 만든 보드게임',
      '가정에서 놀이를 만든 경험을 공유합니다.',
      'other',
      '게시판 이용 기준을 확인해 주세요.',
    ],
    ['주말 체험 교실 참가 안내', '같은 체험 교실을 반복 안내하는 예시입니다.', 'spam', '반복 홍보를 검토해 주세요.'],
  ];
  for (var i = 0; i < items.length; i++) {
    final a = items[i],
        post = 'sample-post-$i',
        target = i == 1 || i == 5 ? 'sample-comment-$i' : post;
    final stamp = ms - (i * 137 + 18) * 60000;
    db.execute(
      '''INSERT INTO community_items(id,kind,title,body,author_alias,tags,source,created_at)
      VALUES(?,'post',?,?,'시연 보호자','["가족"]','synthetic',?)''',
      [post, a[0], a[1], stamp - 3600000],
    );
    if (target != post) {
      db.execute(
        '''INSERT INTO community_items(id,kind,parent_id,title,body,author_alias,source,created_at)
        VALUES(?,'comment',?,'',?,'시연 보호자','synthetic',?)''',
        [target, post, a[1], stamp - 120000],
      );
    }
    final id = 'R-${2401 + i}';
    db.execute(
      'INSERT INTO moderation_reports(id,item_id,reporter_id,category,reason,created_at) VALUES(?,?,?,?,?,?)',
      [id, target, memberId(i + 1), a[2], a[3], stamp],
    );
    if (i > 7) {
      final result = i == 8 ? 'kept' : 'hidden',
          note = i == 8 ? '가족 활동 경험을 공유한 글입니다.' : '동일한 홍보 글이 반복되었습니다.';
      db.execute(
        'UPDATE moderation_reports SET status=?,decided_at=?,handled_by=?,decision_note=? WHERE id=?',
        [result, stamp + 600000, '시연 운영자', note, id],
      );
      if (result == 'hidden')
        db.execute('UPDATE community_items SET hidden=1 WHERE id=?', [target]);
      db.execute(
        "INSERT INTO admin_actions(target_kind,target_id,action,reason,operator,at_ms) VALUES('moderation',?,?,?,'시연 운영자',?)",
        [id, result, note, stamp + 600000],
      );
    }
  }
  db.execute("INSERT INTO member_state VALUES('IC-10147','suspended',1)");
  db.execute(
    "INSERT INTO admin_actions(target_kind,target_id,action,reason,operator,at_ms) VALUES('member','IC-10147','suspended','테스트 계정 점검','시연 운영자',?)",
    [ms - 5 * 3600000],
  );
  // All operational samples are explicitly synthetic and contain no family identifiers.
  for (var day = 0; day < 30; day++) {
    final start = dayStart - day * Store.dayMs,
        span = min(Store.dayMs, ms - start);
    if (span < 1) continue;
    final uploads = 48 + rng.nextInt(68), reports = 20 + rng.nextInt(38);
    for (var i = 0; i < uploads + reports; i++) {
      final upload = i < uploads,
          error = upload
              ? day % 3 == 0 && i == 3
              : day % 4 == 0 && i == uploads + 2;
      final status = error
          ? 'error'
          : !upload && i == uploads + 4
          ? 'insufficient'
          : 'ok';
      db.execute(
        'INSERT INTO ops_events(at_ms,kind,source,outcome,code,request_id) VALUES(?,?,?,?,?,?)',
        [
          start + rng.nextInt(span),
          upload ? 'upload' : 'report',
          'synthetic',
          status,
          error ? (upload ? 'INVALID_REQUEST' : 'MODEL_ERROR') : '',
          'demo-$day-$i',
        ],
      );
    }
  }
}
