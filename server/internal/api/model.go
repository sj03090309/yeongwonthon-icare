package api

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"sort"
	"strings"
	"time"

	"google.golang.org/genai"
)

type ModelObservation struct {
	EvidenceID   string `json:"evidenceId"`
	Category     string `json:"category"`
	Topic        string `json:"topic"`
	DurationMs   int64  `json:"durationMs"`
	SessionCount *int64 `json:"sessionCount"`
	DayOffset    int    `json:"dayOffset"`
	Quality      string `json:"quality"`
	FullDay      bool   `json:"fullDay"`
}
type ModelInput struct {
	Candidates   []string           `json:"candidates"`
	Observations []ModelObservation `json:"observations"`
	Situation    string             `json:"situation"`
	Comparison   *ModelComparison   `json:"comparison,omitempty"`
	primaryTopic string
}
type ModelComparison struct {
	Basis              string  `json:"basis"`
	CurrentDurationMs  int64   `json:"currentDurationMs"`
	BaselineDurationMs float64 `json:"baselineDurationMs"`
	CurrentNightMs     int64   `json:"currentNightMs"`
	BaselineNightMs    float64 `json:"baselineNightMs"`
}
type ModelInterest struct {
	Keyword     string   `json:"keyword"`
	Category    string   `json:"category"`
	EvidenceIDs []string `json:"evidenceIds"`
	Description string   `json:"description"`
}
type ModelAction struct {
	Kind        string   `json:"kind"`
	Title       string   `json:"title"`
	EvidenceIDs []string `json:"evidenceIds"`
}
type ModelOutput struct {
	Interests     []ModelInterest `json:"interests"`
	Actions       []ModelAction   `json:"actions"`
	RelatedTopics []string        `json:"relatedTopics"`
	Limits        []string        `json:"limits"`
}
type Analyzer interface {
	Analyze(context.Context, ModelInput) (ModelOutput, error)
}

type GeminiAnalyzer struct {
	Client *genai.Client
	Model  string
}

const minecraftTopic = "마인크래프트"

var publicCategories = map[string]string{"game": "게임", "education": "교육", "video": "영상", "social": "소셜", "browser": "인터넷", "other": "기타"}

// Only curated public app identifiers may become specific topics. Unknown
// identifiers are never sent to the model. The Minecraft package is listed at
// https://play.google.com/store/apps/details?id=com.mojang.minecraftpe.
func publicTopic(row usageRow) (string, string) {
	categoryKey := row.Category
	if categoryKey == "content" {
		categoryKey = "video"
	}
	category := publicCategories[categoryKey]
	if category == "" {
		category = publicCategories["other"]
	}
	if categoryKey == "game" && (row.AppKey == "com.mojang.minecraftpe" || strings.EqualFold(row.AppKey, "Minecraft")) {
		return minecraftTopic, category
	}
	known := map[string]struct{ category, label string }{
		"roblox":        {"game", "로블록스"},
		"brawlstars":    {"game", "브롤스타즈"},
		"youtube_kids":  {"content", "유튜브 키즈"},
		"naver_webtoon": {"content", "네이버 웹툰"},
		"duolingo":      {"education", "듀오링고"},
		"youtube":       {"content", "유튜브"},
	}
	if app, ok := known[row.AppKey]; ok && row.Category == app.category {
		return app.label, category
	}
	return category, category
}

func NewGeminiAnalyzer(ctx context.Context, key, model string) (*GeminiAnalyzer, error) {
	if key == "" || model == "" {
		return nil, errors.New("Gemini key and model are required")
	}
	client, err := genai.NewClient(ctx, &genai.ClientConfig{APIKey: key, Backend: genai.BackendGeminiAPI})
	if err != nil {
		return nil, err
	}
	return &GeminiAnalyzer{Client: client, Model: model}, nil
}

func (g *GeminiAnalyzer) Analyze(ctx context.Context, input ModelInput) (ModelOutput, error) {
	var output ModelOutput
	data, err := json.Marshal(input)
	if err != nil {
		return output, err
	}
	stringArray := map[string]any{"type": "array", "items": map[string]any{"type": "string"}}
	objectArray := func(props map[string]any, required []string) map[string]any {
		return map[string]any{"type": "array", "items": map[string]any{"type": "object", "properties": props, "required": required}}
	}
	str := map[string]any{"type": "string"}
	schema := map[string]any{"type": "object", "properties": map[string]any{
		"interests":     objectArray(map[string]any{"keyword": str, "category": str, "evidenceIds": stringArray, "description": str}, []string{"keyword", "category", "evidenceIds", "description"}),
		"actions":       objectArray(map[string]any{"kind": str, "title": str, "evidenceIds": stringArray}, []string{"kind", "title", "evidenceIds"}),
		"relatedTopics": stringArray, "limits": stringArray}, "required": []string{"interests", "actions", "relatedTopics", "limits"}}
	ctx, cancel := context.WithTimeout(ctx, 20*time.Second)
	defer cancel()
	noContinuation := false
	config := &genai.GenerateContentConfig{ResponseMIMEType: "application/json", ResponseJsonSchema: schema, AutomaticContinuation: &noContinuation,
		SystemInstruction: genai.NewContentFromText("제공된 익명 집계와 후보만 사용하세요. situation이 insufficient_baseline이면 기간 간 변화를 추론하지 마세요. 관측 범위가 부분적이거나 품질이 불명확하면 이를 고려하세요. 제공되지 않은 주제, 실제 활동, 감정이나 원인을 단정하지 말고 한국어 JSON을 반환하세요.", genai.RoleUser)}
	for attempt := 0; attempt < 2; attempt++ {
		response, callErr := g.Client.Models.GenerateContent(ctx, g.Model, []*genai.Content{genai.NewContentFromText(string(data), genai.RoleUser)}, config)
		if callErr == nil && response != nil {
			err = json.Unmarshal([]byte(response.Text()), &output)
			if err == nil {
				return output, nil
			}
		} else {
			err = callErr
		}
		if ctx.Err() != nil {
			return ModelOutput{}, ctx.Err()
		}
	}
	if err == nil {
		err = errors.New("empty model response")
	}
	return ModelOutput{}, err
}

func enrichReport(result report, rows []usageRow, output ModelOutput) (report, error) {
	if output.Interests == nil || output.Actions == nil || output.RelatedTopics == nil || output.Limits == nil {
		return result, errors.New("model response missing required fields")
	}
	if len(output.Interests) > 5 || len(output.Actions) > 5 || len(output.RelatedTopics) > 10 || len(output.Limits) > 10 {
		return result, errors.New("model response exceeds limits")
	}
	evidence := map[string]string{}
	topicByID := map[string]string{}
	categoriesByTopic := map[string]string{}
	for i, row := range rows {
		if row.DurationMs == nil || *row.DurationMs == 0 {
			continue
		}
		topic, category := publicTopic(row)
		id := fmt.Sprintf("e%d", i+1)
		evidence[id] = row.ID
		topicByID[id] = topic
		categoriesByTopic[topic] = category
	}
	valid := func(ids []string, topic string) bool {
		if len(ids) == 0 || len(ids) > 500 {
			return false
		}
		for _, id := range ids {
			if _, ok := evidence[id]; !ok {
				return false
			}
			if topic != "" && topicByID[id] != topic {
				return false
			}
		}
		return true
	}
	interests := append([]reportInterest{}, result.Interests...)
	updated := map[string]bool{}
	for _, item := range output.Interests {
		category, candidate := categoriesByTopic[item.Keyword]
		if len(item.Keyword) > 100 || len(item.Description) > 500 || !candidate || item.Category != category || updated[item.Keyword] || !valid(item.EvidenceIDs, item.Keyword) {
			continue
		}
		for i := range interests {
			if interests[i].Keyword == item.Keyword && interests[i].Category == category {
				interests[i].Description = item.Description
				updated[item.Keyword] = true
				break
			}
		}
	}
	actions := []any{}
	for _, item := range output.Actions {
		if item.Kind != "conversation" || strings.TrimSpace(item.Title) == "" || len(item.Title) > 300 || !valid(item.EvidenceIDs, "") {
			continue
		}
		ids := []string{}
		for _, id := range item.EvidenceIDs {
			ids = append(ids, evidence[id])
		}
		actions = append(actions, map[string]any{"kind": item.Kind, "title": item.Title, "evidenceIds": ids})
	}
	if len(actions) == 0 {
		actions = result.Actions
	}
	topics := []string{}
	for _, topic := range output.RelatedTopics {
		if _, ok := categoriesByTopic[topic]; ok {
			topics = append(topics, topic)
		}
	}
	for _, limit := range output.Limits {
		if len(limit) > 500 {
			return result, errors.New("model limit too long")
		}
	}
	result.AnalysisMode = "model"
	result.ModelStatus = "ready"
	result.Interests = interests
	result.Actions = actions
	result.RelatedTopics = topics
	result.Limits = append(result.Limits, output.Limits...)
	return result, nil
}

func modelInput(rows []usageRow, end time.Time, situation string, comparison *ModelComparison) ModelInput {
	out := ModelInput{Candidates: []string{}, Observations: []ModelObservation{}, Situation: situation, Comparison: comparison}
	endDate := time.Date(end.Year(), end.Month(), end.Day(), 0, 0, 0, 0, time.UTC)
	seen := map[string]bool{}
	for i, row := range rows {
		if row.DurationMs == nil || *row.DurationMs == 0 {
			continue
		}
		topic, category := publicTopic(row)
		seen[topic] = true
		duration := int64(0)
		if row.DurationMs != nil {
			duration = *row.DurationMs
		}
		day, _ := time.Parse("2006-01-02", row.LocalDate)
		quality := "unknown"
		if row.Quality == "complete" || row.Quality == "estimated" {
			quality = row.Quality
		}
		out.Observations = append(out.Observations, ModelObservation{EvidenceID: fmt.Sprintf("e%d", i+1), Category: category, Topic: topic, DurationMs: duration, SessionCount: row.SessionCount, DayOffset: int(day.Sub(endDate).Hours() / 24), Quality: quality, FullDay: row.fullDay})
	}
	for category := range seen {
		out.Candidates = append(out.Candidates, category)
	}
	sort.Strings(out.Candidates)
	return out
}
