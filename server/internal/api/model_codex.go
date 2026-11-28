package api

import (
	"context"
	"encoding/json"
	"errors"
	"log"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"time"
)

const (
	defaultCodexModel   = "gpt-6.2-sol"
	codexFailureBackoff = 30 * time.Second
)

// CodexAnalyzer requests generic questions for the full app taxonomy once.
// Selecting a question and associating it with observations happen locally.
type CodexAnalyzer struct {
	executable string
	model      string
	mu         sync.Mutex
	questions  map[string]string
	retryAfter time.Time
}

func NewCodexAnalyzer(executable, model string) (*CodexAnalyzer, error) {
	if executable == "" {
		executable = "codex"
	}
	path, err := exec.LookPath(executable)
	if err != nil {
		return nil, errors.New("Codex CLI not found; install it or set ICARE_CODEX_BIN")
	}
	path, err = filepath.Abs(path)
	if err != nil {
		return nil, errors.New("Codex CLI path could not be resolved")
	}
	model = strings.TrimSpace(model)
	if model == "" {
		model = defaultCodexModel
	}
	return &CodexAnalyzer{executable: path, model: model}, nil
}

func (c *CodexAnalyzer) Model() string {
	return c.model
}

func (c *CodexAnalyzer) questionState() (ready, coolingDown bool) {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.questions != nil, time.Now().Before(c.retryAfter)
}

func (c *CodexAnalyzer) Analyze(ctx context.Context, input ModelInput) (ModelOutput, error) {
	for _, observation := range input.Observations {
		if observation.Topic != input.primaryTopic {
			continue
		}
		questions, err := c.questionBank(ctx)
		if err != nil {
			return ModelOutput{}, err
		}
		question, ok := questions[input.primaryTopic]
		if !ok {
			question, ok = questions[observation.Category]
		}
		if !ok {
			break
		}
		return ModelOutput{
			Interests: []ModelInterest{}, RelatedTopics: []string{}, Limits: []string{},
			Actions: []ModelAction{{Kind: "conversation", Title: question, EvidenceIDs: []string{observation.EvidenceID}}},
		}, nil
	}
	return ModelOutput{}, errors.New("no Codex question matches the report topic")
}

func (c *CodexAnalyzer) questionBank(ctx context.Context) (map[string]string, error) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	if c.questions != nil {
		return c.questions, nil
	}
	if time.Now().Before(c.retryAfter) {
		return nil, errors.New("Codex generation retry deferred")
	}
	questions, err := c.generateQuestions(ctx)
	if err != nil {
		if ctx.Err() == nil {
			c.retryAfter = time.Now().Add(codexFailureBackoff)
			log.Printf("Codex questions unavailable (model=%q): %v", c.model, err)
		}
		return nil, err
	}
	c.questions = questions
	c.retryAfter = time.Time{}
	return c.questions, nil
}

// Keeping this signature independent of ModelInput prevents report data from
// being sent to the Codex process.
func (c *CodexAnalyzer) generateQuestions(ctx context.Context) (map[string]string, error) {
	dir, err := os.MkdirTemp("", "icare-codex-")
	if err != nil {
		return nil, errors.New("Codex working directory could not be created")
	}
	defer os.RemoveAll(dir)
	topics := []string{minecraftTopic}
	for _, category := range publicCategories {
		topics = append(topics, category)
	}
	sort.Strings(topics)
	properties := make(map[string]map[string]string, len(topics))
	for _, topic := range topics {
		properties[topic] = map[string]string{"type": "string"}
	}
	schema, err := json.Marshal(map[string]any{"type": "object", "properties": properties, "required": topics, "additionalProperties": false})
	if err != nil {
		return nil, err
	}
	schemaPath := filepath.Join(dir, "schema.json")
	answerPath := filepath.Join(dir, "questions.json")
	if err := os.WriteFile(schemaPath, schema, 0600); err != nil {
		return nil, errors.New("Codex response schema could not be written")
	}
	ctx, cancel := context.WithTimeout(ctx, 35*time.Second)
	defer cancel()
	if err := c.checkLogin(ctx, dir); err != nil {
		return nil, err
	}
	args := []string{
		"exec", "--ephemeral", "--ignore-user-config", "--ignore-rules", "--skip-git-repo-check",
		"--sandbox", "read-only", "--config", `approval_policy="never"`,
		"--config", `forced_login_method="chatgpt"`, "--config", `model_provider="openai"`,
		"--config", `cli_auth_credentials_store="auto"`, "--config", `web_search="disabled"`,
		"--config", "project_doc_max_bytes=0", "--enable", "skip_host_skill_discovery",
		"--disable", "shell_tool", "--disable", "apps", "--disable", "plugins", "--disable", "hooks",
		"--disable", "browser_use", "--disable", "in_app_browser", "--disable", "computer_use",
		"--disable", "view_image", "--disable", "memories", "--disable", "skill_search",
		"--output-schema", schemaPath, "--output-last-message", answerPath, "--color", "never",
		"--model", c.model,
	}
	switch c.model {
	case defaultCodexModel, "gpt-6-luna", "gpt-6.2-astra":
		args = append(args, "--config", `model_reasoning_effort="low"`)
	}
	cmd := c.command(ctx, dir, append(args, "-")...)
	cmd.Stdin = strings.NewReader("부모가 아이에게 그대로 말할 수 있는 짧고 열린 한국어 질문을 다음 각 주제마다 하나 작성하세요. 사용 습관, 실제 활동, 감정 또는 건강상태를 추정하거나 평가하지 마세요. 구체적인 관찰이 없어도 쓸 수 있는 질문을 쓰고 물음표로 끝내세요. 기타는 최근 기억에 남는 일에 관해 물어보세요. 어떤 도구도 사용하지 말고, 응답 스키마의 각 필드에 질문 한 문장만 반환하세요. 주제: " + strings.Join(topics, ", "))
	if err := cmd.Run(); err != nil {
		if ctx.Err() != nil {
			return nil, ctx.Err()
		}
		return nil, errors.New("Codex could not generate conversation questions")
	}
	answer, err := os.ReadFile(answerPath)
	if err != nil {
		return nil, errors.New("Codex did not return conversation questions")
	}
	var questions map[string]string
	if err := json.Unmarshal(answer, &questions); err != nil || len(questions) != len(topics) {
		return nil, errors.New("Codex returned invalid conversation questions")
	}
	for _, topic := range topics {
		question := strings.TrimSpace(questions[topic])
		if len(question) > 300 || !strings.HasSuffix(question, "?") || strings.ContainsAny(question, "\n\r") {
			return nil, errors.New("Codex returned an invalid conversation question")
		}
		questions[topic] = question
	}
	return questions, nil
}

func (c *CodexAnalyzer) checkLogin(ctx context.Context, dir string) error {
	ctx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()
	cmd := c.command(ctx, dir, "login", "status", "--config", `cli_auth_credentials_store="auto"`)
	out, err := cmd.CombinedOutput()
	if err == nil {
		for _, line := range strings.Split(string(out), "\n") {
			if strings.TrimSpace(line) == "Logged in using ChatGPT" {
				return nil
			}
		}
	}
	return errors.New("Codex requires a ChatGPT sign-in via codex login")
}

func (c *CodexAnalyzer) command(ctx context.Context, dir string, args ...string) *exec.Cmd {
	cmd := exec.CommandContext(ctx, c.executable, args...)
	cmd.Dir = dir
	cmd.WaitDelay = time.Second
	cmd.Env = []string{}
	// Pass host paths used to locate Codex and its own credential store.
	// The server environment can contain unrelated secrets and API keys.
	for _, key := range []string{"HOME", "PATH", "CODEX_HOME", "USER", "LOGNAME", "TMPDIR", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "SystemRoot", "APPDATA", "LOCALAPPDATA", "USERPROFILE"} {
		if value, ok := os.LookupEnv(key); ok {
			cmd.Env = append(cmd.Env, key+"="+value)
		}
	}
	return cmd
}
