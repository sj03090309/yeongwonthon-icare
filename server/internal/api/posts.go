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
	rows, err := s.db.QueryContext(r.Context(), `SELECT id,author_alias,source,title,tags FROM community_items
        WHERE kind='post' AND hidden=0 AND (?='' OR source=?) AND (?='' OR EXISTS(SELECT 1 FROM json_each(tags) WHERE value=?))
        ORDER BY created_at DESC,id`, source, source, topic, topic)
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
		if err := rows.Scan(&p.ID, &p.AuthorAlias, &p.Source, &p.Title, &tags); err != nil || json.Unmarshal([]byte(tags), &p.Tags) != nil {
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
	err = tx.QueryRowContext(r.Context(), `SELECT id,author_alias,source,title,body,tags FROM community_items WHERE id=? AND kind='post' AND hidden=0 AND (?='' OR source=?)`, r.PathValue("postID"), source, source).Scan(&p.ID, &p.AuthorAlias, &p.Source, &p.Title, &p.Body, &tags)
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
