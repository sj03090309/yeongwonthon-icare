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

func TestParentPostsFilterSourceInListDetailAndComments(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	_, token := getSession(t, s, "parent")
	_, err = s.db.Exec("INSERT INTO community_items(id,kind,parent_id,title,body,author_alias,source,created_at) VALUES ('notice','post',NULL,'공지','실제 공지','운영자','live',3),('sample-reply','comment','notice','','예시 댓글','시연','synthetic',4),('reply','comment','notice','','실제 댓글','운영자','live',5)")
	if err != nil {
		t.Fatal(err)
	}
	read := func(path string, into any) {
		t.Helper()
		w := callJSON(t, s, http.MethodGet, path, token, nil)
		if w.Code != 200 {
			t.Fatalf("%s: %d", path, w.Code)
		}
		if err := json.Unmarshal(w.Body.Bytes(), into); err != nil {
			t.Fatal(err)
		}
	}
	var list struct{ Posts []post }
	read("/v1/posts?source=live", &list)
	if len(list.Posts) != 1 || list.Posts[0].ID != "notice" {
		t.Fatalf("live posts: %+v", list.Posts)
	}
	var item post
	read("/v1/posts/notice?source=live", &item)
	if len(item.Comments) != 1 || item.Comments[0] != "실제 댓글" || len(item.CommentItems) != 1 || item.CommentItems[0].ID != "reply" {
		t.Fatalf("live detail: %+v", item)
	}
	for route, status := range map[string]int{"/v1/posts/demo-routine?source=live": 404, "/v1/posts?source=typo": 422, "/v1/posts/notice?source=typo": 422} {
		if w := callJSON(t, s, http.MethodGet, route, token, nil); w.Code != status {
			t.Errorf("%s: %d", route, w.Code)
		}
	}
}
