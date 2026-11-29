package api

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestSeedPostsRemainSyntheticAndParentOnly(t *testing.T) {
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
}

func TestParentsWriteLivePostsAndCommentsOncePerRequest(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	parentID, parent := getSession(t, s, "parent")
	_, reader := getSession(t, s, "parent")
	_, child := getSession(t, s, "child")
	write := func(path, token, key, payload string, status int, response any) {
		t.Helper()
		r := httptest.NewRequest(http.MethodPost, path, strings.NewReader(payload))
		if token != "" {
			r.Header.Set("Authorization", "Bearer "+token)
		}
		r.Header.Set("Idempotency-Key", key)
		w := httptest.NewRecorder()
		s.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s: got %d, want %d (%s)", path, w.Code, status, w.Body)
		}
		if response != nil && json.Unmarshal(w.Body.Bytes(), response) != nil {
			t.Fatalf("%s: invalid result %s", path, w.Body)
		}
	}

	const postPath = "/v1/posts"
	const postBody = `{"title":"  게임 이야기  ","body":" 아이와 대화한 경험입니다. ","topic":" 마인크래프트 "}`
	const postKey = "post-attempt"
	write(postPath, "", postKey, postBody, http.StatusUnauthorized, nil)
	write(postPath, child, postKey, postBody, http.StatusForbidden, nil)
	write(postPath, parent, postKey, `{"title":"제목만"}`, http.StatusUnprocessableEntity, nil)
	var created, replayed post
	write(postPath, parent, postKey, postBody, http.StatusCreated, &created)
	if created.ID == "" || created.Source != "live" || created.Title != "게임 이야기" ||
		created.Body != "아이와 대화한 경험입니다." || created.AuthorAlias != communityParentAlias ||
		len(created.Tags) != 1 || created.Tags[0] != "마인크래프트" {
		t.Fatalf("created post = %+v", created)
	}
	write(postPath, parent, postKey, postBody, http.StatusOK, &replayed)
	if replayed.ID != created.ID {
		t.Fatalf("replayed post ID = %q, want %q", replayed.ID, created.ID)
	}
	write(postPath, parent, postKey, `{"title":"바뀐 제목","body":"내용"}`, http.StatusConflict, nil)

	commentPath := postPath + "/" + created.ID + "/comments"
	const commentKey = "comment-attempt"
	const commentBody = `{"body":"  이야기 잘 읽었어요.  "}`
	write(commentPath, child, commentKey, commentBody, http.StatusForbidden, nil)
	write(commentPath, reader, commentKey, `{"body":" "}`, http.StatusUnprocessableEntity, nil)
	write(postPath+"/demo-conversation/comments", reader, commentKey, commentBody, http.StatusNotFound, nil)
	var reply, repeatedReply comment
	write(commentPath, reader, commentKey, commentBody, http.StatusCreated, &reply)
	write(commentPath, reader, commentKey, commentBody, http.StatusOK, &repeatedReply)
	if reply.ID == "" || repeatedReply != reply || reply.Body != "이야기 잘 읽었어요." {
		t.Fatalf("created/replayed comments = %+v / %+v", reply, repeatedReply)
	}
	write(commentPath, reader, commentKey, `{"body":"바뀐 댓글"}`, http.StatusConflict, nil)
	w := callJSON(t, s, http.MethodGet, postPath+"/"+created.ID+"?source=live", parent, nil)
	var detail post
	if w.Code != http.StatusOK || json.Unmarshal(w.Body.Bytes(), &detail) != nil ||
		len(detail.CommentItems) != 1 || detail.CommentItems[0] != reply {
		t.Fatalf("post detail: %d %s", w.Code, w.Body)
	}
	w = callJSON(t, s, http.MethodGet, postPath+"?source=live&topic=마인크래프트", reader, nil)
	var feed struct{ Posts []post }
	if w.Code != http.StatusOK || json.Unmarshal(w.Body.Bytes(), &feed) != nil ||
		len(feed.Posts) != 1 || feed.Posts[0].ID != created.ID {
		t.Fatalf("live topic feed: %d %s", w.Code, w.Body)
	}

	if _, err := s.db.Exec("UPDATE community_items SET hidden=1 WHERE id=?", created.ID); err != nil {
		t.Fatal(err)
	}
	write(commentPath, reader, commentKey, commentBody, http.StatusNotFound, nil)
	write(postPath, parent, postKey, postBody, http.StatusNotFound, nil)
	if _, err := s.db.Exec("INSERT INTO member_state VALUES (?,'suspended',1)", parentID); err != nil {
		t.Fatal(err)
	}
	write(postPath, parent, "post-after-suspension", postBody, http.StatusUnauthorized, nil)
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

func TestPostsShowOnlyLinkedActiveParentSubscriptionBadge(t *testing.T) {
	s, err := New(Config{DatabasePath: t.TempDir() + "/db.sqlite3", DemoCode: "secret"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	_, viewer := getSession(t, s, "parent")
	blueID, blueToken := getSession(t, s, "parent")
	goldID, goldToken := getSession(t, s, "parent")
	basicID, basicToken := getSession(t, s, "parent")
	suspendedID, suspendedToken := getSession(t, s, "parent")
	childID, _ := getSession(t, s, "child")
	expectBillingPlan(t, billingPOST(s, "demo-checkout", viewer, `{"planId":"gold"}`, "change"), "gold")
	expectBillingPlan(t, billingPOST(s, "demo-checkout", blueToken, `{"planId":"blue"}`, "change"), "blue")
	expectBillingPlan(t, billingPOST(s, "demo-checkout", goldToken, `{"planId":"gold"}`, "change"), "gold")
	expectBillingPlan(t, billingPOST(s, "demo-checkout", basicToken, `{"planId":"blue"}`, "change"), "blue")
	expectBillingPlan(t, billingPOST(s, "cancel", basicToken, "{}", "cancel"), "basic")
	expectBillingPlan(t, billingPOST(s, "demo-checkout", suspendedToken, `{"planId":"blue"}`, "change"), "blue")

	if _, err := s.db.Exec("INSERT INTO member_state VALUES(?,'suspended',1)", suspendedID); err != nil {
		t.Fatal(err)
	}
	// A manually imported child subscription must not turn into an author badge.
	if _, err := s.db.Exec("INSERT INTO subscriptions(user_id,plan_id,updated_at) VALUES(?,'gold','2026-11-29T00:00:00Z')", childID); err != nil {
		t.Fatal(err)
	}

	type postLink struct{ id, source, authorID, expected string }
	links := []postLink{
		{"blue", "live", blueID, "blue"},
		{"gold", "live", goldID, "gold"},
		{"basic", "live", basicID, ""},
		{"suspended", "live", suspendedID, ""},
		{"child", "live", childID, ""},
		{"alias-only", "live", "", ""},
		{"sample", "synthetic", goldID, ""},
		{"hidden", "live", goldID, ""},
	}
	for _, link := range links {
		if _, err := s.db.Exec(`INSERT INTO community_items(id,kind,title,body,author_alias,source,created_at,hidden)
			VALUES(?,'post',?,'게시글 내용','동일 별칭',?,3,?)`, link.id, link.id, link.source, link.id == "hidden"); err != nil {
			t.Fatal(err)
		}
		if link.authorID == "" {
			continue
		}
		if _, err := s.db.Exec("INSERT INTO community_post_authors(post_id,user_id) VALUES(?,?)", link.id, link.authorID); err != nil {
			t.Fatal(err)
		}
	}
	get := func(path string, into any) {
		t.Helper()
		w := callJSON(t, s, http.MethodGet, path, viewer, nil)
		if err := json.Unmarshal(w.Body.Bytes(), into); err != nil || w.Code != http.StatusOK {
			t.Fatalf("%s: %d %s %v", path, w.Code, w.Body, err)
		}
	}
	checkBadge := func(id string, data map[string]any, expected string) {
		t.Helper()
		value, present := data["authorBadge"]
		if (expected == "" && present) || (expected != "" && (!present || value != expected)) {
			t.Errorf("%s: authorBadge=%v, present=%v, want=%q", id, value, present, expected)
		}
		if jsonID, present := data["authorId"]; present {
			t.Errorf("%s leaked author ID: %v", id, jsonID)
		}
	}

	var list struct{ Posts []map[string]any }
	get("/v1/posts", &list)
	index := map[string]map[string]any{}
	for _, item := range list.Posts {
		index[item["id"].(string)] = item
	}
	for _, link := range links {
		if link.id == "hidden" {
			if _, listed := index[link.id]; listed {
				t.Fatal("hidden post listed")
			}
			if w := callJSON(t, s, http.MethodGet, "/v1/posts/hidden?source=live", viewer, nil); w.Code != http.StatusNotFound {
				t.Fatalf("hidden post: status=%d", w.Code)
			}
			continue
		}
		listItem, listed := index[link.id]
		if !listed {
			t.Fatalf("post %s missing from list", link.id)
		}
		checkBadge(link.id, listItem, link.expected)
		var item map[string]any
		get("/v1/posts/"+link.id+"?source="+link.source, &item)
		checkBadge(link.id, item, link.expected)
	}

	expectBillingPlan(t, billingPOST(s, "cancel", goldToken, "{}", "cancel"), "basic")
	var updated map[string]any
	get("/v1/posts/gold?source=live", &updated)
	checkBadge("gold after cancellation", updated, "")
}
