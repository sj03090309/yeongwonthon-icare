package api

import (
	"encoding/json"
	"net/http"
	"strings"
	"testing"
)

func TestUploadObservabilityStoresOutcomeWithoutActivityIdentifiers(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	_, childID, child := testFamily(t, s)
	batch := sampleBatch("private-batch", 1000)
	row := batch["usage"].([]map[string]any)[0]
	row["appKey"], row["id"] = "private-app", "private-evidence"
	if w := postJSON(t, s, "/v1/activity/batches", child, batch); w.Code != 200 {
		t.Fatal(w.Body)
	}
	s.jobs.Wait()
	var source, outcome, code, requestID string
	if err := s.db.QueryRow("SELECT source,outcome,code,request_id FROM ops_events WHERE kind='upload' ORDER BY id DESC LIMIT 1").Scan(&source, &outcome, &code, &requestID); err != nil {
		t.Fatal(err)
	}
	if source != "synthetic" || outcome != "ok" || code != "" || requestID == "" {
		t.Fatalf("upload event: %q %q %q %q", source, outcome, code, requestID)
	}
	data := source + outcome + code + requestID
	for _, secret := range []string{"private-batch", "private-app", "private-evidence", childID, child} {
		if strings.Contains(data, secret) {
			t.Fatalf("upload event exposes %q", secret)
		}
	}
}

func TestModerationAndSuspensionReachAndroid(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parentID, parent := getSession(t, s, "parent")
	_, child := getSession(t, s, "child")
	path := "/v1/posts/demo-conversation/reports"
	report := map[string]string{"reason": "게시글에 광고 링크가 있어요.", "category": "spam"}
	if w := postJSON(t, s, path, child, report); w.Code != http.StatusForbidden {
		t.Fatalf("child report: %d", w.Code)
	}
	var firstID string
	for i := 0; i < 2; i++ {
		w := postJSON(t, s, path, parent, report)
		var body struct {
			ID string `json:"moderationId"`
		}
		if w.Code < 200 || w.Code >= 300 || json.Unmarshal(w.Body.Bytes(), &body) != nil || body.ID == "" {
			t.Fatalf("report: %d %s", w.Code, w.Body.String())
		}
		if i == 0 {
			firstID = body.ID
		} else if body.ID != firstID {
			t.Fatal("duplicate report")
		}
	}
	if _, err = s.db.Exec("UPDATE community_items SET hidden=1 WHERE id='demo-conversation'"); err != nil {
		t.Fatal(err)
	}
	if w := callJSON(t, s, http.MethodGet, "/v1/posts/demo-conversation", parent, nil); w.Code != 404 {
		t.Fatalf("hidden detail: %d", w.Code)
	}
	w := callJSON(t, s, http.MethodGet, "/v1/posts?topic=게임", parent, nil)
	var list struct{ Posts []post }
	if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &list) != nil || len(list.Posts) != 0 {
		t.Fatalf("hidden list: %s", w.Body.String())
	}
	if _, err = s.db.Exec("INSERT INTO member_state(user_id,status,revision) VALUES(?,'suspended',1)", parentID); err != nil {
		t.Fatal(err)
	}
	if w := callJSON(t, s, http.MethodGet, "/v1/me", parent, nil); w.Code == 200 {
		t.Fatal("suspended account authenticated")
	}
}

func TestRestoredTestDeviceGetsNewSessionForSameAccount(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	device, err := randomToken()
	if err != nil {
		t.Fatal(err)
	}
	input := map[string]string{"role": "parent", "demo_access_code": "secret", "device_credential": device}
	signIn := func() (id, token string) {
		t.Helper()
		w := postJSON(t, s, "/v1/sessions/demo", "", input)
		var result struct {
			Token string
			User  struct{ ID string }
		}
		if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &result) != nil || result.User.ID == "" || result.Token == "" {
			t.Fatal("expected a parent session")
		}
		return result.User.ID, result.Token
	}
	id, original := signIn()
	if _, err := s.db.Exec("INSERT INTO member_state VALUES(?,'suspended',1)", id); err != nil {
		t.Fatal(err)
	}
	if _, err := s.db.Exec("UPDATE sessions SET revoked_at='now' WHERE user_id=?", id); err != nil {
		t.Fatal(err)
	}
	if w := postJSON(t, s, "/v1/sessions/demo", "", input); w.Code != 403 {
		t.Fatalf("suspended sign in: %d", w.Code)
	}
	if _, err := s.db.Exec("UPDATE member_state SET status='active',revision=2 WHERE user_id=?", id); err != nil {
		t.Fatal(err)
	}
	same, fresh := signIn()
	if same != id || fresh == original {
		t.Fatal("restore did not preserve account and replace token")
	}
	if w := callJSON(t, s, "GET", "/v1/me", original, nil); w.Code != 401 {
		t.Fatalf("revoked token: %d", w.Code)
	}
	if w := callJSON(t, s, "GET", "/v1/me", fresh, nil); w.Code != 200 {
		t.Fatalf("new token: %d", w.Code)
	}
}

func TestHiddenCommentIsOmittedFromBothCommentRepresentations(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	_, parent := getSession(t, s, "parent")
	for _, id := range []string{"first", "second"} {
		if _, err := s.db.Exec("INSERT INTO community_items(id,kind,parent_id,title,body,author_alias,source,created_at) VALUES(?,'comment','demo-conversation','',?,'test','synthetic',1)", id, id); err != nil {
			t.Fatal(err)
		}
	}
	reason := map[string]string{"category": "privacy", "reason": "연락처 노출"}
	if w := postJSON(t, s, "/v1/posts/demo-routine/comments/first/reports", parent, reason); w.Code != 404 {
		t.Fatalf("wrong parent: %d", w.Code)
	}
	if w := postJSON(t, s, "/v1/posts/demo-conversation/comments/first/reports", parent, reason); w.Code != 200 {
		t.Fatalf("report: %d", w.Code)
	}
	if _, err := s.db.Exec("UPDATE community_items SET hidden=1 WHERE id='first'"); err != nil {
		t.Fatal(err)
	}
	w := callJSON(t, s, "GET", "/v1/posts/demo-conversation", parent, nil)
	var item post
	if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &item) != nil || len(item.Comments) != 1 || item.Comments[0] != "second" || len(item.CommentItems) != 1 || item.CommentItems[0].ID != "second" {
		t.Fatal("hidden comment must be omitted from both mobile response formats")
	}
}
