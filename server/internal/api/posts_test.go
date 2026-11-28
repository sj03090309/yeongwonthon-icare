package api

import (
	"encoding/json"
	"net/http"
	"testing"
)

func TestPostsAreSyntheticReadOnlyAndParentOnly(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	_, parent := getSession(t, s, "parent")
	_, child := getSession(t, s, "child")
	if w := callJSON(t, s, http.MethodGet, "/v1/posts", child, nil); w.Code != 403 {
		t.Fatalf("child: %d", w.Code)
	}
	w := callJSON(t, s, http.MethodGet, "/v1/posts", parent, nil)
	var result struct {
		Posts []struct {
			ID     string `json:"id"`
			Source string `json:"source"`
		} `json:"posts"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil || w.Code != 200 || len(result.Posts) == 0 || result.Posts[0].Source != "synthetic" {
		t.Fatalf("list: %d %s %v", w.Code, w.Body, err)
	}
	if w = callJSON(t, s, http.MethodGet, "/v1/posts/"+result.Posts[0].ID, parent, nil); w.Code != 200 {
		t.Fatalf("detail: %d", w.Code)
	}
	if w = callJSON(t, s, http.MethodGet, "/v1/posts/unknown", parent, nil); w.Code != 404 {
		t.Fatalf("missing: %d", w.Code)
	}
	if w = postJSON(t, s, "/v1/posts", parent, map[string]string{"title": "test"}); w.Code != 405 {
		t.Fatalf("write: %d", w.Code)
	}
}
