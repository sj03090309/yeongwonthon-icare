CREATE TABLE IF NOT EXISTS users (id TEXT PRIMARY KEY, role TEXT NOT NULL, created_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS sessions (token_hash TEXT PRIMARY KEY, user_id TEXT NOT NULL REFERENCES users(id), expires_at TEXT NOT NULL, revoked_at TEXT);
CREATE TABLE IF NOT EXISTS subscriptions (
  user_id TEXT PRIMARY KEY REFERENCES users(id),
  plan_id TEXT NOT NULL CHECK(plan_id IN ('basic','blue','gold')),
  status TEXT NOT NULL DEFAULT 'active' CHECK(status = 'active'),
  updated_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS billing_events (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id),
  request_key TEXT NOT NULL,
  previous_plan_id TEXT NOT NULL CHECK(previous_plan_id IN ('basic','blue','gold')),
  plan_id TEXT NOT NULL CHECK(plan_id IN ('basic','blue','gold')),
  amount_krw INTEGER NOT NULL CHECK(amount_krw >= 0),
  billing_mode TEXT NOT NULL DEFAULT 'simulated' CHECK(billing_mode = 'simulated'),
  created_at TEXT NOT NULL,
  UNIQUE(user_id,request_key)
);
-- A successful same-plan request consumes its key without recording a transaction.
CREATE TABLE IF NOT EXISTS billing_requests (
  user_id TEXT NOT NULL REFERENCES users(id),
  request_key TEXT NOT NULL,
  plan_id TEXT NOT NULL CHECK(plan_id IN ('basic','blue','gold')),
  PRIMARY KEY(user_id,request_key)
);
CREATE TABLE IF NOT EXISTS demo_attempts (client TEXT NOT NULL, attempted_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS families (id TEXT PRIMARY KEY, created_at TEXT NOT NULL, region_code TEXT);
CREATE TABLE IF NOT EXISTS family_members (family_id TEXT NOT NULL REFERENCES families(id), user_id TEXT NOT NULL UNIQUE REFERENCES users(id), role TEXT NOT NULL, PRIMARY KEY(family_id,user_id));
CREATE TABLE IF NOT EXISTS child_profiles (child_id TEXT PRIMARY KEY REFERENCES users(id), display_name TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS invites (code_hash TEXT PRIMARY KEY, family_id TEXT NOT NULL REFERENCES families(id), issuer_id TEXT NOT NULL REFERENCES users(id), expires_at TEXT NOT NULL, used_at TEXT);
CREATE TABLE IF NOT EXISTS child_device_accounts (
  credential_hash TEXT PRIMARY KEY,
  child_id TEXT NOT NULL UNIQUE REFERENCES users(id),
  invite_hash TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS consents (child_id TEXT PRIMARY KEY REFERENCES users(id), family_id TEXT NOT NULL REFERENCES families(id), version TEXT NOT NULL, scopes TEXT NOT NULL, enabled INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS consent_requests (child_id TEXT NOT NULL REFERENCES users(id), request_key TEXT NOT NULL, payload_hash TEXT NOT NULL, PRIMARY KEY(child_id, request_key));
CREATE TABLE IF NOT EXISTS invite_attempts (client TEXT NOT NULL, attempted_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS activity_batches (child_id TEXT NOT NULL REFERENCES users(id), batch_id TEXT NOT NULL, payload_hash TEXT NOT NULL, received_at TEXT NOT NULL, PRIMARY KEY(child_id,batch_id));
CREATE TABLE IF NOT EXISTS usage_daily (child_id TEXT NOT NULL REFERENCES users(id), source TEXT NOT NULL, local_date TEXT NOT NULL, app_key TEXT NOT NULL, data TEXT NOT NULL, PRIMARY KEY(child_id,source,local_date,app_key));
CREATE INDEX IF NOT EXISTS usage_evidence_lookup ON usage_daily(child_id,source,json_extract(data,'$.id'));
CREATE TABLE IF NOT EXISTS usage_goals (child_id TEXT NOT NULL REFERENCES users(id), app_key TEXT NOT NULL, daily_limit_ms INTEGER NOT NULL, PRIMARY KEY(child_id,app_key));
CREATE TABLE IF NOT EXISTS app_policies (child_id TEXT NOT NULL REFERENCES users(id), app_key TEXT NOT NULL, mode TEXT NOT NULL, daily_limit_ms INTEGER, PRIMARY KEY(child_id,app_key));
CREATE TABLE IF NOT EXISTS reports (child_id TEXT NOT NULL REFERENCES users(id), source TEXT NOT NULL, input_hash TEXT NOT NULL, report_json TEXT NOT NULL, stale INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(child_id,source));
CREATE TABLE IF NOT EXISTS model_calls (family_id TEXT NOT NULL REFERENCES families(id), called_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS report_jobs (child_id TEXT NOT NULL REFERENCES users(id), source TEXT NOT NULL, job_id TEXT NOT NULL, period_end TEXT NOT NULL, status TEXT NOT NULL, PRIMARY KEY(child_id,source));

-- The Android API and the Dart console open the same file and use this schema.
CREATE TABLE IF NOT EXISTS demo_device_accounts (
  credential_hash TEXT PRIMARY KEY, user_id TEXT NOT NULL UNIQUE REFERENCES users(id)
);
CREATE TABLE IF NOT EXISTS member_state (
  user_id TEXT PRIMARY KEY REFERENCES users(id), status TEXT NOT NULL CHECK(status IN ('active','suspended')), revision INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS community_items (
  id TEXT PRIMARY KEY, kind TEXT NOT NULL CHECK(kind IN ('post','comment')),
  parent_id TEXT REFERENCES community_items(id), title TEXT NOT NULL, body TEXT NOT NULL,
  author_alias TEXT NOT NULL, tags TEXT NOT NULL DEFAULT '[]', source TEXT NOT NULL,
  created_at INTEGER NOT NULL, hidden INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS community_post_authors (
  post_id TEXT PRIMARY KEY REFERENCES community_items(id) ON DELETE CASCADE,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE
);
CREATE TABLE IF NOT EXISTS community_comment_authors (
  comment_id TEXT PRIMARY KEY REFERENCES community_items(id) ON DELETE CASCADE,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE
);
INSERT OR IGNORE INTO community_items(id,kind,title,body,author_alias,tags,source,created_at)
VALUES ('demo-conversation','post','아이와 게임 이야기를 시작해 보세요','오늘 즐거웠던 순간을 편하게 물어보는 대화 예시입니다.','시연용 보호자','["대화","게임"]','synthetic',2),
       ('demo-routine','post','함께 생활 습관을 정하는 방법','서로의 일정을 이야기하고 함께 실천할 목표를 정하는 예시입니다.','시연용 보호자','["생활 습관"]','synthetic',1);
CREATE TABLE IF NOT EXISTS moderation_reports (
  id TEXT PRIMARY KEY, item_id TEXT NOT NULL REFERENCES community_items(id), reporter_id TEXT NOT NULL REFERENCES users(id),
  category TEXT NOT NULL, reason TEXT NOT NULL, created_at INTEGER NOT NULL,
  status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','hidden','kept')),
  decided_at INTEGER, handled_by TEXT, decision_note TEXT, UNIQUE(item_id,reporter_id)
);
CREATE INDEX IF NOT EXISTS moderation_status_time ON moderation_reports(status,created_at);
CREATE TABLE IF NOT EXISTS admin_actions (
  id INTEGER PRIMARY KEY, target_kind TEXT NOT NULL, target_id TEXT NOT NULL,
  action TEXT NOT NULL, reason TEXT NOT NULL, operator TEXT NOT NULL, at_ms INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS admin_actions_target ON admin_actions(target_kind,target_id,id);
CREATE TABLE IF NOT EXISTS ops_events (
  id INTEGER PRIMARY KEY, at_ms INTEGER NOT NULL, kind TEXT NOT NULL, source TEXT NOT NULL,
  outcome TEXT NOT NULL, code TEXT NOT NULL DEFAULT '', request_id TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS ops_source_time ON ops_events(source,at_ms);
CREATE TABLE IF NOT EXISTS admin_sessions(token_hash TEXT PRIMARY KEY, operator TEXT NOT NULL, expires_ms INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS admin_login_attempts(client TEXT NOT NULL, at_ms INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS admin_totp_counters(scope TEXT PRIMARY KEY, counter INTEGER NOT NULL);

CREATE TRIGGER IF NOT EXISTS observe_report_created AFTER INSERT ON reports
BEGIN
  INSERT INTO ops_events(at_ms,kind,source,outcome,code,request_id)
  VALUES(CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER),'report', NEW.source,
    CASE WHEN json_extract(NEW.report_json,'$.modelStatus')='error' THEN 'error'
         WHEN json_extract(NEW.report_json,'$.modelStatus')='rate_limited' THEN 'limited'
         WHEN json_extract(NEW.report_json,'$.status') IN ('insufficient','empty') THEN 'insufficient'
         WHEN json_extract(NEW.report_json,'$.analysisMode')='rule_based' THEN 'rules' ELSE 'ok' END,
    CASE WHEN json_extract(NEW.report_json,'$.modelStatus')='error' THEN
      CASE WHEN NEW.stale=1 THEN 'MODEL_ERROR_PREVIOUS' ELSE 'MODEL_ERROR' END ELSE '' END, lower(hex(randomblob(12))));
END;

CREATE TRIGGER IF NOT EXISTS observe_report_refreshed AFTER UPDATE OF report_json ON reports
BEGIN
  INSERT INTO ops_events(at_ms,kind,source,outcome,code,request_id)
  VALUES(CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER),'report', NEW.source,
    CASE WHEN json_extract(NEW.report_json,'$.modelStatus')='error' THEN 'error'
         WHEN json_extract(NEW.report_json,'$.modelStatus')='rate_limited' THEN 'limited'
         WHEN json_extract(NEW.report_json,'$.status') IN ('insufficient','empty') THEN 'insufficient'
         WHEN json_extract(NEW.report_json,'$.analysisMode')='rule_based' THEN 'rules' ELSE 'ok' END,
    CASE WHEN json_extract(NEW.report_json,'$.modelStatus')='error' THEN
      CASE WHEN NEW.stale=1 THEN 'MODEL_ERROR_PREVIOUS' ELSE 'MODEL_ERROR' END ELSE '' END, lower(hex(randomblob(12))));
END;

-- Upgraded workers record the actual failure ID and distinguish cancelled jobs.
DROP TRIGGER IF EXISTS observe_job_failure;

CREATE TRIGGER IF NOT EXISTS observe_usage_consent_revoked AFTER UPDATE OF enabled, scopes ON consents
WHEN OLD.enabled=1
 AND EXISTS (SELECT 1 FROM json_each(OLD.scopes) WHERE value='usage')
 AND (NEW.enabled<>1 OR NOT EXISTS (SELECT 1 FROM json_each(NEW.scopes) WHERE value='usage'))
BEGIN
  INSERT INTO ops_events(at_ms,kind,source,outcome,code,request_id)
  VALUES(CAST(strftime('%s','now') AS INTEGER)*1000 + CAST(substr(strftime('%f','now'),4,3) AS INTEGER),
    'consent','shared','revoked','',lower(hex(randomblob(12))));
END;
