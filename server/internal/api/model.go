package api

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"sort"
	"time"

	"google.golang.org/genai"
)

type ModelObservation struct {
	EvidenceID   string `json:"evidenceId"`
	Category     string `json:"category"`
	DurationMs   int64  `json:"durationMs"`
	SessionCount *int64 `json:"sessionCount"`
}
type ModelInput struct {
	Candidates   []string           `json:"candidates"`
	Observations []ModelObservation `json:"observations"`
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
		SystemInstruction: genai.NewContentFromText("제공된 익명 집계와 후보만 사용하세요. 제공되지 않은 주제, 실제 활동, 감정이나 원인을 단정하지 말고 한국어 JSON을 반환하세요.", genai.RoleUser)}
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
	categories := map[string]string{"game": "게임", "education": "교육", "video": "영상", "social": "소셜", "browser": "인터넷", "other": "기타"}
	evidence := map[string]string{}
	categoryByID := map[string]string{}
	candidates := map[string]bool{}
	for i, row := range rows {
		if row.DurationMs == nil || *row.DurationMs == 0 {
			continue
		}
		category := categories[row.Category]
		if category == "" {
			category = "기타"
		}
		id := fmt.Sprintf("e%d", i+1)
		evidence[id] = row.ID
		categoryByID[id] = category
		candidates[category] = true
	}
	valid := func(ids []string, category string) bool {
		if len(ids) == 0 || len(ids) > 500 {
			return false
		}
		for _, id := range ids {
			if _, ok := evidence[id]; !ok {
				return false
			}
			if category != "" && categoryByID[id] != category {
				return false
			}
		}
		return true
	}
	interests := []reportInterest{}
	for _, item := range output.Interests {
		if len(item.Keyword) > 100 || len(item.Description) > 500 || !candidates[item.Keyword] || item.Category != item.Keyword || !valid(item.EvidenceIDs, item.Keyword) {
			continue
		}
		ids := []string{}
		for _, id := range item.EvidenceIDs {
			ids = append(ids, evidence[id])
		}
		score := 0
		for _, old := range result.Interests {
			for i, row := range rows {
				if fmt.Sprintf("e%d", i+1) == item.EvidenceIDs[0] && old.Category == row.Category && old.Score > score {
					score = old.Score
				}
			}
		}
		interests = append(interests, reportInterest{Keyword: item.Keyword, Category: item.Category, Score: score, Confidence: "low", EvidenceIDs: ids, Description: item.Description})
	}
	actions := []any{}
	for _, item := range output.Actions {
		if item.Kind != "conversation" || len(item.Title) > 300 || !valid(item.EvidenceIDs, "") {
			continue
		}
		ids := []string{}
		for _, id := range item.EvidenceIDs {
			ids = append(ids, evidence[id])
		}
		actions = append(actions, map[string]any{"kind": item.Kind, "title": item.Title, "evidenceIds": ids})
	}
	topics := []string{}
	for _, topic := range output.RelatedTopics {
		if candidates[topic] {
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

func modelInput(rows []usageRow) ModelInput {
	categories := map[string]string{"game": "게임", "education": "교육", "video": "영상", "social": "소셜", "browser": "인터넷", "other": "기타"}
	out := ModelInput{Candidates: []string{}, Observations: []ModelObservation{}}
	seen := map[string]bool{}
	for i, row := range rows {
		if row.DurationMs == nil || *row.DurationMs == 0 {
			continue
		}
		category := categories[row.Category]
		if category == "" {
			category = "기타"
		}
		seen[category] = true
		duration := int64(0)
		if row.DurationMs != nil {
			duration = *row.DurationMs
		}
		out.Observations = append(out.Observations, ModelObservation{EvidenceID: fmt.Sprintf("e%d", i+1), Category: category, DurationMs: duration, SessionCount: row.SessionCount})
	}
	for category := range seen {
		out.Candidates = append(out.Candidates, category)
	}
	sort.Strings(out.Candidates)
	return out
}
