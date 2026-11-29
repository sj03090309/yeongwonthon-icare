package api

import (
	"database/sql"
	"encoding/json"
	"errors"
	"net/http"
	"strings"
	"time"
	"unicode/utf8"
)

type post struct {
	ID           string    `json:"id"`
	AuthorAlias  string    `json:"authorAlias"`
	AuthorBadge  string    `json:"authorBadge,omitempty"`
	Source       string    `json:"source"`
	Title        string    `json:"title"`
	Tags         []string  `json:"tags"`
	Body         string    `json:"body,omitempty"`
	Comments     []string  `json:"comments,omitempty"`
	CommentItems []comment `json:"commentItems,omitempty"`
}
type comment struct {
	ID   string `json:"id"`
	Body string `json:"body"`
}

const postAuthorBadgeSQL = `COALESCE((
        SELECT sub.plan_id FROM community_post_authors author
        JOIN users u ON u.id=author.user_id AND u.role='parent'
        JOIN subscriptions sub ON sub.user_id=u.id AND sub.status='active' AND sub.plan_id IN ('blue','gold')
        LEFT JOIN member_state state ON state.user_id=u.id
        WHERE author.post_id=item.id AND item.source='live' AND COALESCE(state.status,'active')='active'
    ),'')`

const communityParentAlias = "보호자"

func communityItemID(w http.ResponseWriter, r *http.Request, authorID, kind, parentID string) (string, bool) {
	keys := r.Header.Values("Idempotency-Key")
	if len(keys) != 0 {
		if len(keys) != 1 || !validConsentRequestKey(keys[0]) {
			writeError(w, http.StatusBadRequest, "INVALID_REQUEST")
			return "", false
		}
		return hashed(strings.Join([]string{"community", kind, parentID, authorID, keys[0]}, "\x00")), true
	}
	id, err := randomToken()
	if err != nil {
		writeError(w, http.StatusInternalServerError, "INTERNAL_ERROR")
		return "", false
	}
	return id, true
}

func (s *Server) communityWriteTx(w http.ResponseWriter, r *http.Request, authorID string) *sql.Tx {
	tx, err := s.db.BeginTx(r.Context(), nil)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "INTERNAL_ERROR")
		return nil
	}
	// Check suspension within the write transaction as well as during authentication.
	var active int
	err = tx.QueryRowContext(r.Context(), `SELECT 1 FROM users u
		LEFT JOIN member_state m ON m.user_id=u.id
		WHERE u.id=? AND u.role='parent' AND COALESCE(m.status,'active')='active'`, authorID).Scan(&active)
	if err == nil {
		return tx
	}
	_ = tx.Rollback()
	if errors.Is(err, sql.ErrNoRows) {
		writeError(w, http.StatusUnauthorized, "UNAUTHENTICATED")
	} else {
		writeError(w, http.StatusInternalServerError, "INTERNAL_ERROR")
	}
	return nil
}

func (s *Server) createPost(w http.ResponseWriter, r *http.Request) {
	author, ok := s.role(w, r, "parent")
	if !ok {
		return
	}
	var input struct {
		Title string `json:"title"`
		Body  string `json:"body"`
		Topic string `json:"topic"`
	}
	if !decode(w, r, &input) {
		return
	}
	input.Title = strings.TrimSpace(input.Title)
	input.Body = strings.TrimSpace(input.Body)
	input.Topic = strings.TrimSpace(input.Topic)
	if input.Title == "" || utf8.RuneCountInString(input.Title) > 100 ||
		input.Body == "" || utf8.RuneCountInString(input.Body) > 4000 ||
		utf8.RuneCountInString(input.Topic) > 80 {
		writeError(w, http.StatusUnprocessableEntity, "INVALID_REQUEST")
		return
	}
	id, ok := communityItemID(w, r, author.ID, "post", "")
	if !ok {
		return
	}
	result := post{ID: id, AuthorAlias: communityParentAlias, Source: "live", Title: input.Title, Body: input.Body, Tags: []string{}}
	if input.Topic != "" {
		result.Tags = append(result.Tags, input.Topic)
	}
	tags, _ := json.Marshal(result.Tags)
	tx := s.communityWriteTx(w, r, author.ID)
	if tx == nil {
		return
	}
	defer tx.Rollback()
	ctx := r.Context()
	insert, err := tx.ExecContext(ctx, `INSERT INTO community_items(id,kind,title,body,author_alias,tags,source,created_at)
		VALUES (?,'post',?,?,?,?,'live',?) ON CONFLICT(id) DO NOTHING`,
		id, result.Title, result.Body, result.AuthorAlias, string(tags), time.Now().UnixMilli())
	if err != nil {
		writeError(w, http.StatusInternalServerError, "INTERNAL_ERROR")
		return
	}
	count, err := insert.RowsAffected()
	if err != nil {
		writeError(w, http.StatusInternalServerError, "INTERNAL_ERROR")
		return
	}
	status := http.StatusOK
	if count == 1 {
		if _, err := tx.ExecContext(ctx, "INSERT INTO community_post_authors(post_id,user_id) VALUES(?,?)", id, author.ID); err != nil {
			writeError(w, http.StatusInternalServerError, "INTERNAL_ERROR")
			return
		}
		status = http.StatusCreated
	}

	var title, body, storedTags string
	err = tx.QueryRowContext(ctx, `SELECT item.title,item.body,item.tags,`+postAuthorBadgeSQL+`
		FROM community_items item JOIN community_post_authors a ON a.post_id=item.id
		WHERE item.id=? AND a.user_id=? AND item.kind='post' AND item.source='live' AND item.hidden=0`,
		id, author.ID).Scan(&title, &body, &storedTags, &result.AuthorBadge)
	if errors.Is(err, sql.ErrNoRows) {
		writeError(w, http.StatusNotFound, "NOT_FOUND")
		return
	}
	if err != nil {
		writeError(w, http.StatusInternalServerError, "INTERNAL_ERROR")
		return
	}
	if title != result.Title || body != result.Body || storedTags != string(tags) {
		writeError(w, http.StatusConflict, "CONFLICT")
		return
	}
	if err := tx.Commit(); err != nil {
		writeError(w, http.StatusInternalServerError, "INTERNAL_ERROR")
		return
	}
	writeJSON(w, status, result)
}

func (s *Server) createComment(w http.ResponseWriter, r *http.Request) {
	author, ok := s.role(w, r, "parent")
	if !ok {
		return
	}
	var input struct {
		Body string `json:"body"`
	}
	if !decode(w, r, &input) {
		return
	}
	input.Body = strings.TrimSpace(input.Body)
	if input.Body == "" || utf8.RuneCountInString(input.Body) > 1000 {
		writeError(w, http.StatusUnprocessableEntity, "INVALID_REQUEST")
		return
	}
	postID := r.PathValue("postID")
	id, ok := communityItemID(w, r, author.ID, "comment", postID)
	if !ok {
		return
	}
	tx := s.communityWriteTx(w, r, author.ID)
	if tx == nil {
		return
	}
	defer tx.Rollback()
	ctx := r.Context()
	insert, err := tx.ExecContext(ctx, `INSERT INTO community_items(id,kind,parent_id,title,body,author_alias,source,created_at)
		SELECT ?,'comment',p.id,'',?,?,'live',? FROM community_items p
		WHERE p.id=? AND p.kind='post' AND p.source='live' AND p.hidden=0 ON CONFLICT(id) DO NOTHING`,
		id, input.Body, communityParentAlias, time.Now().UnixMilli(), postID)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "INTERNAL_ERROR")
		return
	}
	count, err := insert.RowsAffected()
	if err != nil {
		writeError(w, http.StatusInternalServerError, "INTERNAL_ERROR")
		return
	}
	status := http.StatusOK
	if count == 1 {
		if _, err := tx.ExecContext(ctx, "INSERT INTO community_comment_authors(comment_id,user_id) VALUES(?,?)", id, author.ID); err != nil {
			writeError(w, http.StatusInternalServerError, "INTERNAL_ERROR")
			return
		}
		status = http.StatusCreated
	}

	result := comment{ID: id}
	err = tx.QueryRowContext(ctx, `SELECT i.body FROM community_items i
		JOIN community_comment_authors a ON a.comment_id=i.id
		JOIN community_items p ON p.id=i.parent_id AND p.kind='post' AND p.source='live' AND p.hidden=0
		WHERE i.id=? AND i.parent_id=? AND a.user_id=? AND i.kind='comment' AND i.source='live' AND i.hidden=0`,
		id, postID, author.ID).Scan(&result.Body)
	if errors.Is(err, sql.ErrNoRows) {
		writeError(w, http.StatusNotFound, "NOT_FOUND")
		return
	}
	if err != nil {
		writeError(w, http.StatusInternalServerError, "INTERNAL_ERROR")
		return
	}
	if result.Body != input.Body {
		writeError(w, http.StatusConflict, "CONFLICT")
		return
	}
	if err := tx.Commit(); err != nil {
		writeError(w, http.StatusInternalServerError, "INTERNAL_ERROR")
		return
	}
	writeJSON(w, status, result)
}

func (s *Server) listPosts(w http.ResponseWriter, r *http.Request) {
	if _, ok := s.role(w, r, "parent"); !ok {
		return
	}
	source := r.URL.Query().Get("source")
	if source != "" && !validSource(source) {
		writeError(w, 422, "INVALID_REQUEST")
		return
	}
	topic, cursor := r.URL.Query().Get("topic"), r.URL.Query().Get("cursor")
	rows, err := s.db.QueryContext(r.Context(), `SELECT item.id,item.author_alias,item.source,item.title,item.tags,`+postAuthorBadgeSQL+`
        FROM community_items item
        WHERE item.kind='post' AND item.hidden=0 AND (?='' OR item.source=?)
          AND (?='' OR EXISTS(SELECT 1 FROM json_each(item.tags) WHERE value=?))
        ORDER BY item.created_at DESC,item.id`, source, source, topic, topic)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	defer rows.Close()
	posts := []post{}
	passed := cursor == ""
	for rows.Next() {
		var p post
		var tags string
		if err := rows.Scan(&p.ID, &p.AuthorAlias, &p.Source, &p.Title, &tags, &p.AuthorBadge); err != nil || json.Unmarshal([]byte(tags), &p.Tags) != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
		if passed {
			posts = append(posts, p)
		} else if p.ID == cursor {
			passed = true
		}
	}
	if rows.Err() != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	if !passed {
		writeError(w, 400, "INVALID_REQUEST")
		return
	}
	writeJSON(w, 200, map[string]any{"posts": posts, "nextCursor": nil})
}

func (s *Server) getPost(w http.ResponseWriter, r *http.Request) {
	if _, ok := s.role(w, r, "parent"); !ok {
		return
	}
	source := r.URL.Query().Get("source")
	if source != "" && !validSource(source) {
		writeError(w, 422, "INVALID_REQUEST")
		return
	}
	var p post
	var tags string
	tx, err := s.db.BeginTx(r.Context(), &sql.TxOptions{ReadOnly: true})
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	defer tx.Rollback()
	err = tx.QueryRowContext(r.Context(), `SELECT item.id,item.author_alias,item.source,item.title,item.body,item.tags,`+postAuthorBadgeSQL+`
        FROM community_items item
        WHERE item.id=? AND item.kind='post' AND item.hidden=0 AND (?='' OR item.source=?)`, r.PathValue("postID"), source, source).
		Scan(&p.ID, &p.AuthorAlias, &p.Source, &p.Title, &p.Body, &tags, &p.AuthorBadge)
	if errors.Is(err, sql.ErrNoRows) {
		writeError(w, 404, "NOT_FOUND")
		return
	}
	if err != nil || json.Unmarshal([]byte(tags), &p.Tags) != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	rows, err := tx.QueryContext(r.Context(), "SELECT id,body FROM community_items WHERE kind='comment' AND parent_id=? AND hidden=0 AND (?='' OR source=?) ORDER BY created_at,id", p.ID, source, source)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	defer rows.Close()
	for rows.Next() {
		var c comment
		if rows.Scan(&c.ID, &c.Body) != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
		p.Comments = append(p.Comments, c.Body)
		p.CommentItems = append(p.CommentItems, c)
	}
	if rows.Err() != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	writeJSON(w, 200, p)
}

func (s *Server) submitModeration(w http.ResponseWriter, r *http.Request) {
	u, ok := s.role(w, r, "parent")
	if !ok {
		return
	}
	var input struct {
		Category string `json:"category"`
		Reason   string `json:"reason"`
	}
	if !decode(w, r, &input) {
		return
	}
	input.Reason = strings.TrimSpace(input.Reason)
	if input.Category == "" {
		input.Category = "other"
	}
	switch input.Category {
	case "spam", "abuse", "privacy", "other":
	default:
		writeError(w, 422, "INVALID_REQUEST")
		return
	}
	if input.Reason == "" || utf8.RuneCountInString(input.Reason) > 500 {
		writeError(w, 422, "INVALID_REQUEST")
		return
	}
	kind, id := "post", r.PathValue("postID")
	if cid := r.PathValue("commentID"); cid != "" {
		kind, id = "comment", cid
	}
	resultID, err := randomToken()
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	tx, err := s.db.BeginTx(r.Context(), nil)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	defer tx.Rollback()
	_, err = tx.ExecContext(r.Context(), `INSERT INTO moderation_reports(id,item_id,reporter_id,category,reason,created_at)
      SELECT ?,i.id,?,?,?,? FROM community_items i LEFT JOIN community_items p ON p.id=i.parent_id
      WHERE i.id=? AND i.kind=? AND i.hidden=0 AND (i.kind='post' OR (p.id=? AND p.hidden=0))
      ON CONFLICT(item_id,reporter_id) DO NOTHING`, resultID, u.ID, input.Category, input.Reason, time.Now().UnixMilli(), id, kind, r.PathValue("postID"))
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	err = tx.QueryRowContext(r.Context(), `SELECT m.id FROM moderation_reports m JOIN community_items i ON i.id=m.item_id
       WHERE m.item_id=? AND m.reporter_id=? AND i.kind=? AND (i.kind='post' OR i.parent_id=?)`, id, u.ID, kind, r.PathValue("postID")).Scan(&resultID)
	if errors.Is(err, sql.ErrNoRows) {
		writeError(w, 404, "NOT_FOUND")
		return
	}
	if err != nil || tx.Commit() != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	writeJSON(w, 200, map[string]string{"moderationId": resultID})
}
