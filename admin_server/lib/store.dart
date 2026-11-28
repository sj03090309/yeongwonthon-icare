import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

typedef Json = Map<String, dynamic>;

class ApiError implements Exception {
  final int status;
  final String message;
  const ApiError(this.status, this.message);
}

class Store {
  final Database db;
  Store(String path, String schemaPath, {void Function(Store)? initialize})
    : db = sqlite3.open(path) {
    try {
      db.execute('PRAGMA busy_timeout=5000');
      db.execute('PRAGMA foreign_keys=ON');
      final schema = File(schemaPath).readAsStringSync();
      transaction(() {
        db.execute(schema);
        initialize?.call(this);
      });
      db.execute('PRAGMA journal_mode=WAL');
    } catch (_) {
      db.close();
      rethrow;
    }
  }
  List<Json> rows(String query, [List<Object?> args = const []]) =>
      db.select(query, args).map((r) => Json.from(r)).toList();
  int count(String query, [List<Object?> args = const []]) =>
      db.select(query, args).first.values.first as int;
  T transaction<T>(T Function() work, {bool write = true}) {
    db.execute(write ? 'BEGIN IMMEDIATE' : 'BEGIN');
    try {
      final result = work();
      db.execute('COMMIT');
      return result;
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  static const dayMs = 86400000;
  static const kstMs = 9 * 3600000;
  static const _reportSelect = '''
    SELECT m.id,m.item_id AS itemId,i.kind,i.title,COALESCE(p.title,i.title) AS postTitle,
      i.source,m.category,m.created_at AS createdAt,m.status
    FROM moderation_reports m JOIN community_items i ON i.id=m.item_id
    LEFT JOIN community_items p ON p.id=i.parent_id''';
  Json overview(
    int days,
    String source, {
    String errorKind = '',
    String errorCode = '',
  }) => transaction(() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final endDay = (now + kstMs) ~/ dayMs, firstDay = endDay - days + 1;
    final from = firstDay * dayMs - kstMs;
    final bins = List.generate(
      days,
      (i) => <String, dynamic>{
        'day': (firstDay + i) * dayMs - kstMs,
        'uploads': 0,
        'reports': 0,
        'errors': 0,
      },
    );
    final groups = rows(
      '''SELECT CAST((at_ms+?)/? AS INTEGER) AS day,kind,outcome,count(*) AS n
      FROM ops_events
      WHERE source=? AND kind IN ('upload','report') AND at_ms BETWEEN ? AND ?
      GROUP BY day,kind,outcome''',
      [kstMs, dayMs, source, from, now],
    );
    int uploadSuccesses = 0,
        uploadErrors = 0,
        reportErrors = 0,
        complete = 0,
        insufficient = 0,
        limited = 0,
        rules = 0;
    for (final g in groups) {
      final bin = bins[(g['day'] as int) - firstDay], n = g['n'] as int;
      if (g['kind'] == 'upload') {
        switch (g['outcome']) {
          case 'ok':
            uploadSuccesses += n;
            bin['uploads'] += n;
          case 'error':
            uploadErrors += n;
            bin['errors'] += n;
        }
      } else {
        switch (g['outcome']) {
          case 'error':
            reportErrors += n;
            bin['errors'] += n;
          case 'insufficient':
            insufficient += n;
          case 'limited':
            limited += n;
          case 'ok':
          case 'rules':
            complete += n;
            bin['reports'] += n;
            if (g['outcome'] == 'rules') rules += n;
        }
      }
    }
    final last = rows(
      '''SELECT MAX(CASE WHEN kind='upload' AND outcome='ok' THEN at_ms END) AS lastUpload,
      MAX(CASE WHEN kind='report' AND outcome IN ('ok','rules') THEN at_ms END) AS lastReport
      FROM ops_events WHERE source=? AND at_ms<=?''',
      [source, now],
    ).single;
    final accounts = rows(
      """SELECT COUNT(*) AS members,COUNT(CASE WHEN role='parent' THEN 1 END) AS parents,
      COUNT(CASE WHEN role='child' THEN 1 END) AS children FROM users WHERE role IN ('parent','child')""",
    ).single;
    final reviewQueue = rows(
      "$_reportSelect WHERE m.status='pending' ORDER BY m.created_at,m.id LIMIT 4",
    );
    final errorGroups = rows(
      '''SELECT kind,code,count(*) AS n,max(at_ms) AS lastAt FROM ops_events
      WHERE source=? AND kind IN ('upload','report') AND outcome='error' AND at_ms BETWEEN ? AND ?
      GROUP BY kind,code ORDER BY lastAt DESC,kind,code''',
      [source, from, now],
    );
    final matchingErrors = errorGroups
        .where(
          (g) =>
              (errorKind.isEmpty || g['kind'] == errorKind) &&
              (errorCode.isEmpty || g['code'] == errorCode),
        )
        .fold<int>(0, (total, g) => total + (g['n'] as int));
    return {
      ...accounts,
      ...last,
      'billing': _billingSnapshot(),
      'asOf': now,
      'periodStart': from,
      'days': days,
      'source': source,
      'series': bins,
      'families': count(
        """SELECT count(*) FROM families f WHERE EXISTS
        (SELECT 1 FROM family_members WHERE family_id=f.id AND role='parent') AND EXISTS
        (SELECT 1 FROM family_members WHERE family_id=f.id AND role='child')""",
      ),
      'pending': count(
        "SELECT count(*) FROM moderation_reports WHERE status='pending'",
      ),
      'oldestPending': reviewQueue.isEmpty
          ? null
          : reviewQueue.first['createdAt'],
      'reviewQueue': reviewQueue,
      'attempts': uploadSuccesses + uploadErrors,
      'uploadSuccesses': uploadSuccesses,
      'uploadErrors': uploadErrors,
      'reportErrors': reportErrors,
      'completed': complete,
      'insufficient': insufficient,
      'limited': limited,
      'rules': rules,
      'reportPending': count(
        "SELECT count(*) FROM report_jobs WHERE source=? AND status='pending'",
        [source],
      ),
      'consentRevocations': count(
        """SELECT count(*) FROM ops_events WHERE source='shared' AND kind='consent'
        AND outcome='revoked' AND at_ms BETWEEN ? AND ?""",
        [from, now],
      ),
      'recentReports': rows(
        "$_reportSelect WHERE m.status='pending' ORDER BY m.created_at DESC,m.id LIMIT 4",
      ),
      'errorGroups': errorGroups,
      'matchingErrors': matchingErrors,
      'recentErrors': rows(
        '''SELECT kind,code,at_ms AS atMs,request_id AS requestId FROM ops_events
        WHERE source=? AND kind IN ('upload','report') AND outcome='error' AND at_ms BETWEEN ? AND ?
        AND (?='' OR kind=?) AND (?='' OR code=?) ORDER BY at_ms DESC,id DESC LIMIT 30''',
        [source, from, now, errorKind, errorKind, errorCode, errorCode],
      ),
    };
  }, write: false);

  Json billingOverview() => transaction(_billingSnapshot, write: false);

  Json _billingSnapshot() {
    final hasSubscriptions =
        count(
          "SELECT COUNT(*) FROM sqlite_schema WHERE type='table' AND name='subscriptions'",
        ) !=
        0;
    final planId = hasSubscriptions ? "COALESCE(s.plan_id,'basic')" : "'basic'";
    final subscriptionJoin = hasSubscriptions
        ? "LEFT JOIN subscriptions s ON s.user_id=u.id AND s.status='active'"
        : '';
    final accounts = rows('''
      SELECT $planId AS planId, COUNT(*) AS accounts
      FROM users u
      LEFT JOIN member_state m ON m.user_id=u.id
      $subscriptionJoin
      WHERE u.role='parent' AND COALESCE(m.status,'active')='active'
      GROUP BY 1
    ''');
    final counts = {'basic': 0, 'blue': 0, 'gold': 0};
    for (final row in accounts) {
      counts[row['planId'] as String] = row['accounts'] as int;
    }
    // The display metric uses current plan prices from the documented catalog.
    const blueMonthlyPriceKrw = 9900, goldMonthlyPriceKrw = 19900;
    return {
      'billingMode': 'simulated',
      'currency': 'KRW',
      'planCounts': counts,
      'simulatedMonthlyEquivalentKrw':
          counts['blue']! * blueMonthlyPriceKrw +
          counts['gold']! * goldMonthlyPriceKrw,
      'actualCollectedKrw': 0,
    };
  }

  static const _memberWhere =
      """FROM users u LEFT JOIN member_state s ON s.user_id=u.id
    WHERE u.role IN ('parent','child')""";
  static const _memberFields =
      """u.id,u.role,u.created_at AS createdAt,COALESCE(s.status,'active') AS status,COALESCE(s.revision,0) AS revision""";
  Json members(String q, String role, String status, int offset) {
    final where =
        "$_memberWhere AND (?='' OR instr(lower(u.id),lower(?))>0) AND (?='' OR u.role=?) AND (?='' OR COALESCE(s.status,'active')=?)";
    final args = <Object?>[q, q, role, role, status, status];
    return transaction(
      () => {
        'total': count('SELECT COUNT(*) $where', args),
        'items': rows(
          'SELECT $_memberFields $where ORDER BY u.created_at DESC,u.id LIMIT 15 OFFSET ?',
          [...args, offset],
        ),
      },
      write: false,
    );
  }

  Json member(String id) {
    final result = rows('SELECT $_memberFields $_memberWhere AND u.id=?', [id]);
    if (result.isEmpty) throw const ApiError(404, '해당 회원을 찾을 수 없습니다.');
    return {...result.single, 'history': history('member', id)};
  }

  List<Json> history(String kind, String id) => rows(
    '''SELECT action,reason,operator,at_ms AS atMs
    FROM admin_actions WHERE target_kind=? AND target_id=? ORDER BY id DESC''',
    [kind, id],
  );
  void _audit(
    String kind,
    String id,
    String action,
    String reason,
    String operator,
  ) {
    db.execute(
      'INSERT INTO admin_actions(target_kind,target_id,action,reason,operator,at_ms) VALUES(?,?,?,?,?,?)',
      [
        kind,
        id,
        action,
        reason,
        operator,
        DateTime.now().millisecondsSinceEpoch,
      ],
    );
  }

  Json setMember(
    String id,
    String status,
    int revision,
    String reason,
    String operator,
  ) => transaction(() {
    final old = member(id);
    if (old['revision'] != revision) {
      final history = old['history'] as List<Json>;
      if (old['revision'] == revision + 1 &&
          old['status'] == status &&
          history.isNotEmpty &&
          history.first['action'] == status &&
          history.first['reason'] == reason &&
          history.first['operator'] == operator) {
        return old;
      }
      throw const ApiError(409, '다른 조치가 먼저 적용되었습니다. 새로고침 후 확인해 주세요.');
    }
    if (old['status'] == status)
      throw const ApiError(409, '이미 같은 상태입니다. 회원 이력을 확인해 주세요.');
    db.execute(
      '''INSERT INTO member_state(user_id,status,revision) VALUES(?,?,1)
      ON CONFLICT(user_id) DO UPDATE SET status=excluded.status,revision=member_state.revision+1''',
      [id, status],
    );
    if (status == 'suspended') {
      db.execute(
        'UPDATE sessions SET revoked_at=? WHERE user_id=? AND revoked_at IS NULL',
        [DateTime.now().toUtc().toIso8601String(), id],
      );
    }
    _audit('member', id, status, reason, operator);
    return member(id);
  });

  Json cases(String status, String kind, int offset) {
    const where = " WHERE (?='' OR m.status=?) AND (?='' OR i.kind=?)";
    final args = <Object?>[status, status, kind, kind];
    final order = status == 'pending' ? 'ASC' : 'DESC';
    return transaction(
      () => {
        'total': count(
          'SELECT COUNT(*) FROM moderation_reports m JOIN community_items i ON i.id=m.item_id $where',
          args,
        ),
        'items': rows(
          "$_reportSelect $where ORDER BY m.created_at $order,m.id LIMIT 15 OFFSET ?",
          [...args, offset],
        ),
      },
      write: false,
    );
  }

  Json caseDetail(String id) {
    final r = rows(
      '''SELECT m.id,i.id AS itemId,i.kind,i.title,i.body,i.source,MAX(i.hidden,COALESCE(p.hidden,0)) AS hidden,COALESCE(p.title,i.title) AS postTitle,
      m.category,m.reason,m.created_at AS createdAt,m.status,m.decided_at AS decidedAt,
      m.decision_note AS decisionNote,m.handled_by AS handledBy
      FROM moderation_reports m JOIN community_items i ON i.id=m.item_id LEFT JOIN community_items p ON p.id=i.parent_id WHERE m.id=?''',
      [id],
    );
    if (r.isEmpty) throw const ApiError(404, '신고를 찾을 수 없습니다.');
    return {...r.single, 'history': history('moderation', id)};
  }

  Json decide(String id, String decision, String note, String operator) =>
      transaction(() {
        final old = caseDetail(id);
        if (old['status'] == decision &&
            old['decisionNote'] == note &&
            old['handledBy'] == operator) {
          return old;
        }
        if (old['status'] != 'pending')
          throw const ApiError(409, '이미 처리한 신고입니다.');
        if (decision == 'kept' && old['hidden'] == 1)
          throw const ApiError(409, '원문이나 상위 게시글이 이미 숨김 상태입니다.');
        if (decision == 'hidden')
          db.execute('UPDATE community_items SET hidden=1 WHERE id=?', [
            old['itemId'],
          ]);
        db.execute(
          'UPDATE moderation_reports SET status=?,decided_at=?,handled_by=?,decision_note=? WHERE id=?',
          [decision, DateTime.now().millisecondsSinceEpoch, operator, note, id],
        );
        _audit('moderation', id, decision, note, operator);
        return caseDetail(id);
      });
}
