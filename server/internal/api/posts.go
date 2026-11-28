package api

import "net/http"

type post struct {
	ID          string   `json:"id"`
	AuthorAlias string   `json:"authorAlias"`
	Source      string   `json:"source"`
	Title       string   `json:"title"`
	Tags        []string `json:"tags"`
	Body        string   `json:"body,omitempty"`
	Comments    []string `json:"comments,omitempty"`
}

var seedPosts = []post{
	{ID: "demo-conversation", AuthorAlias: "시연용 보호자", Source: "synthetic", Title: "아이와 게임 이야기를 시작해 보세요", Tags: []string{"대화", "게임"}, Body: "오늘 즐거웠던 순간을 편하게 물어보는 대화 예시입니다."},
	{ID: "demo-routine", AuthorAlias: "시연용 보호자", Source: "synthetic", Title: "함께 생활 습관을 정하는 방법", Tags: []string{"생활 습관"}, Body: "서로의 일정을 이야기하고 함께 실천할 목표를 정하는 예시입니다."},
}

func (s *Server) listPosts(w http.ResponseWriter, r *http.Request) {
	if _, ok := s.role(w, r, "parent"); !ok {
		return
	}
	topic, cursor := r.URL.Query().Get("topic"), r.URL.Query().Get("cursor")
	filtered := make([]post, 0, len(seedPosts))
	for _, p := range seedPosts {
		matches := topic == ""
		for _, tag := range p.Tags {
			if tag == topic {
				matches = true
			}
		}
		if matches {
			filtered = append(filtered, p)
		}
	}
	if cursor != "" {
		found := -1
		for i, p := range filtered {
			if p.ID == cursor {
				found = i
				break
			}
		}
		if found < 0 {
			writeError(w, 400, "INVALID_REQUEST")
			return
		}
		filtered = filtered[found+1:]
	}
	for i := range filtered {
		filtered[i].Body = ""
		filtered[i].Comments = nil
	}
	writeJSON(w, 200, map[string]any{"posts": filtered, "nextCursor": nil})
}

func (s *Server) getPost(w http.ResponseWriter, r *http.Request) {
	if _, ok := s.role(w, r, "parent"); !ok {
		return
	}
	for _, p := range seedPosts {
		if p.ID == r.PathValue("postID") {
			p.Comments = []string{}
			writeJSON(w, 200, p)
			return
		}
	}
	writeError(w, 404, "NOT_FOUND")
}
