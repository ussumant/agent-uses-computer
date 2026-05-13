package main

import (
	"archive/zip"
	"bytes"
	"encoding/csv"
	"encoding/json"
	"errors"
	"fmt"
	"html"
	"io"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"
)

const (
	defaultModel         = "gpt-5.5"
	defaultFallbackModel = "gpt-5.5"
	defaultReasoning     = "medium"
	highReasoning        = "high"
	outputReasoning      = "low"
	confidenceThreshold  = 0.50
)

type commandInput struct {
	Prompt           string        `json:"prompt"`
	OutputRoot       string        `json:"outputRoot"`
	WorkspaceRoot    string        `json:"workspaceRoot"`
	AllowedReadRoots []string      `json:"allowedReadRoots,omitempty"`
	RecentContext    []contextItem `json:"recent_context,omitempty"`
	ActiveContextID  string        `json:"active_context_id,omitempty"`
	ActiveTask       *taskThread   `json:"active_task,omitempty"`
	Plan             *plan         `json:"plan,omitempty"`
	AllowSend        bool          `json:"allowSend"`
	RiskOverride     string        `json:"riskOverride,omitempty"`
}

type taskThread struct {
	ID              string   `json:"id,omitempty"`
	Title           string   `json:"title,omitempty"`
	RootRunID       string   `json:"rootRunID,omitempty"`
	ActiveContextID string   `json:"activeContextID,omitempty"`
	RunIDs          []string `json:"runIDs,omitempty"`
	LastAnswer      string   `json:"lastAnswer,omitempty"`
	PrimaryArtifact string   `json:"primaryArtifact,omitempty"`
	Status          string   `json:"status,omitempty"`
}

type envelope struct {
	Plan  *plan  `json:"plan,omitempty"`
	Error string `json:"error,omitempty"`
}

type plan struct {
	Status               string         `json:"status"`
	Confidence           float64        `json:"confidence"`
	MissingSlots         []string       `json:"missing_slots"`
	Ambiguities          []string       `json:"ambiguities"`
	UserMessage          string         `json:"user_message"`
	SuggestedPrompt      *string        `json:"suggested_prompt"`
	Clarification        *clarification `json:"clarification"`
	Steps                []step         `json:"steps"`
	VerifierExpectations []string       `json:"verifier_expectations"`
	RiskNotes            []string       `json:"risk_notes"`
}

type step struct {
	ID   string         `json:"id"`
	Tool string         `json:"tool"`
	Args map[string]any `json:"args"`
}

type clarification struct {
	Question            string                `json:"question"`
	Options             []clarificationOption `json:"options"`
	RecommendedOptionID *string               `json:"recommended_option_id"`
	FreeformAllowed     bool                  `json:"freeform_allowed"`
	Reason              string                `json:"reason"`
}

type clarificationOption struct {
	ID     string  `json:"id"`
	Label  string  `json:"label"`
	Detail *string `json:"detail"`
	Prompt *string `json:"prompt"`
}

type event struct {
	Kind          string        `json:"kind"`
	Stage         *string       `json:"stage,omitempty"`
	Message       string        `json:"message"`
	Progress      float64       `json:"progress"`
	ArtifactPaths []string      `json:"artifactPaths"`
	ContextItems  []contextItem `json:"contextItems,omitempty"`
}

type pdfTextDocument struct {
	SourcePath string        `json:"source_path"`
	Pages      []pdfTextPage `json:"pages"`
}

type pdfTextPage struct {
	Page int    `json:"page"`
	Text string `json:"text"`
}

type pdfQueryResult struct {
	Answer     string           `json:"answer"`
	Records    []pdfQueryRecord `json:"records"`
	Totals     []pdfQueryTotal  `json:"totals"`
	Confidence float64          `json:"confidence"`
	Notes      []string         `json:"notes"`
}

type pdfQueryRecord struct {
	Date        string `json:"date"`
	Description string `json:"description"`
	Vendor      string `json:"vendor"`
	TxnID       string `json:"txn_id"`
	Debit       string `json:"debit"`
	Credit      string `json:"credit"`
	Balance     string `json:"balance"`
	Page        int    `json:"page"`
	RawText     string `json:"raw_text"`
}

type pdfQueryTotal struct {
	Label string `json:"label"`
	Value string `json:"value"`
}

type fileInspection struct {
	Path               string    `json:"path"`
	Name               string    `json:"name"`
	Extension          string    `json:"extension"`
	Kind               string    `json:"kind"`
	Size               int64     `json:"size"`
	ModifiedAt         time.Time `json:"modified_at"`
	Readable           bool      `json:"readable"`
	ExtractionStrategy string    `json:"extraction_strategy"`
}

type textDocument struct {
	SourcePath string     `json:"source_path"`
	Kind       string     `json:"kind"`
	Text       string     `json:"text"`
	Pages      []textPage `json:"pages"`
}

type textPage struct {
	Page int    `json:"page"`
	Text string `json:"text"`
}

type tableResult struct {
	Summary    string              `json:"summary"`
	Columns    []string            `json:"columns"`
	Rows       []map[string]string `json:"rows"`
	Confidence float64             `json:"confidence"`
	Notes      []string            `json:"notes"`
}

type webSearchResult struct {
	Query string          `json:"query"`
	Items []webSearchItem `json:"items"`
}

type webSearchItem struct {
	Title   string `json:"title"`
	URL     string `json:"url"`
	Snippet string `json:"snippet"`
}

type browserObservation struct {
	Action         string                `json:"action"`
	URL            string                `json:"url"`
	Title          string                `json:"title"`
	Text           string                `json:"text"`
	Links          []browserObservedLink `json:"links"`
	Buttons        []string              `json:"buttons"`
	Forms          []string              `json:"forms"`
	Downloads      []string              `json:"downloads"`
	ScreenshotPath string                `json:"screenshotPath"`
	Error          string                `json:"error"`
}

type browserObservedLink struct {
	Text string `json:"text"`
	URL  string `json:"url"`
}

type contextItem struct {
	ID               string   `json:"id"`
	Kind             string   `json:"kind"`
	Label            string   `json:"label"`
	Value            string   `json:"value"`
	Path             *string  `json:"path"`
	Source           string   `json:"source"`
	CreatedAt        any      `json:"createdAt"`
	Confidence       float64  `json:"confidence"`
	SupportedActions []string `json:"supportedActions"`
	IsActive         bool     `json:"isActive,omitempty"`
}

type contactResult struct {
	Name   string   `json:"name"`
	Email  string   `json:"email"`
	Phone  string   `json:"phone"`
	Values []string `json:"values"`
}

type messageDraft struct {
	RecipientName string
	Handle        string
	Body          string
	Attachments   []string
}

func main() {
	if len(os.Args) < 2 {
		fail("usage: go-planner <plan|execute>")
	}
	mode := os.Args[1]

	var input commandInput
	if err := json.NewDecoder(os.Stdin).Decode(&input); err != nil {
		logf("invalid command input: %v", err)
		fail("invalid command input: " + err.Error())
	}
	logf(
		"mode=%s prompt=%q outputRoot=%q workspaceRoot=%q allowedReadRoots=%v recentContext=%d planProvided=%t allowSend=%t riskOverride=%q",
		mode,
		input.Prompt,
		input.OutputRoot,
		input.WorkspaceRoot,
		input.AllowedReadRoots,
		len(input.RecentContext),
		input.Plan != nil,
		input.AllowSend,
		input.RiskOverride,
	)
	if err := validateRoots(input); err != nil {
		logf("root validation failed: %v", err)
		fail(err.Error())
	}

	switch mode {
	case "plan":
		p, err := draftPlan(input)
		if err != nil {
			logf("planning failed: %v", err)
			fail(err.Error())
		}
		logPlan("plan result", p)
		writeJSON(envelope{Plan: p})
	case "execute":
		p := input.Plan
		if p == nil {
			var err error
			p, err = draftPlan(input)
			if err != nil {
				logf("planning during execute failed: %v", err)
				emit("verificationFailed", nil, err.Error(), 1, nil)
				os.Exit(1)
			}
		}
		if err := executePlan(input, *p); err != nil {
			logf("execution failed: %v", err)
			emit("verificationFailed", nil, err.Error(), 1, nil)
			os.Exit(1)
		}
	default:
		logf("unknown mode: %s", mode)
		fail("unknown mode: " + mode)
	}
}

func draftPlan(input commandInput) (*plan, error) {
	if fake := os.Getenv("AUC_PLANNER_FAKE_RESPONSE"); fake != "" {
		logf("loading fake planner response from %q", fake)
		data, err := os.ReadFile(fake)
		if err != nil {
			return nil, err
		}
		var p plan
		if err := json.Unmarshal(data, &p); err != nil {
			return nil, err
		}
		result := canonicalizePlan(input, normalizePlan(input.Prompt, &p))
		logPlan("fake plan normalized", result)
		return result, nil
	}

	apiKey := os.Getenv("OPENAI_API_KEY")
	if apiKey == "" {
		return nil, errors.New("OPENAI_API_KEY is required for the Go LLM planner")
	}

	model := getenv("OPENAI_MODEL", defaultModel)
	reasoningEffort := planningReasoningEffort(input)
	logf("requesting OpenAI Responses plan model=%q reasoning=%q", model, reasoningEffort)
	system := plannerPrompt(input)
	body := map[string]any{
		"model": model,
		"input": []map[string]any{
			{
				"role": "system",
				"content": []map[string]string{{
					"type": "input_text",
					"text": system,
				}},
			},
			{
				"role": "user",
				"content": []map[string]string{{
					"type": "input_text",
					"text": input.Prompt,
				}},
			},
		},
		"text": map[string]any{
			"format": map[string]any{
				"type":   "json_schema",
				"name":   "auc_tool_planner_plan",
				"strict": true,
				"schema": responseSchema(),
			},
		},
	}
	addReasoning(body, reasoningEffort)

	data, err := json.Marshal(body)
	if err != nil {
		return nil, err
	}

	req, err := http.NewRequest("POST", "https://api.openai.com/v1/responses", bytes.NewReader(data))
	if err != nil {
		return nil, err
	}
	req.Header.Set("Authorization", "Bearer "+apiKey)
	req.Header.Set("Content-Type", "application/json")

	client := &http.Client{Timeout: 90 * time.Second}
	resp, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()

	respData, _ := io.ReadAll(resp.Body)
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		logf("planner request failed status=%d body=%s", resp.StatusCode, truncateForLog(string(respData), 1000))
		return nil, fmt.Errorf("planner request failed with HTTP %d: %s", resp.StatusCode, string(respData))
	}

	text, err := responseOutputText(respData)
	if err != nil {
		return nil, err
	}
	logf("received planner output text bytes=%d", len(text))
	var p plan
	if err := json.Unmarshal([]byte(text), &p); err != nil {
		logf("planner output JSON decode failed: %v text=%s", err, truncateForLog(text, 1000))
		return nil, err
	}
	result := canonicalizePlan(input, normalizePlan(input.Prompt, &p))
	logPlan("openai plan normalized", result)
	return result, nil
}

func plannerPrompt(input commandInput) string {
	overrideInstruction := "No user risk override is active."
	switch input.RiskOverride {
	case "medium", "high":
		overrideInstruction = fmt.Sprintf("The user selected Run Anyway with %s risk tolerance. For ambiguous public web/search/download tasks, you may choose a reasonable default such as the first relevant public result, return status \"ready\", include risk_notes, and keep confidence at or above 0.50. Do not override missing local file paths, missing recipients, credentials, private data access, login, posting, purchases, account settings, or other blocked actions.", input.RiskOverride)
	}
	return fmt.Sprintf(`You are the planner for a macOS agent. Think through the user's request and return one JSON plan.

Default model: %s. Fallback model: %s. Default reasoning effort: %s.
Use browser tools by default for confident web-facing work when it is likely to be fast.
Rendered browser tools are first-class for navigation/discovery. Prefer browser.navigate/browser.observe/browser.extractLinks for dynamic pages, then switch to web.download or document/file tools once a concrete URL/path is known.
Use structured tools for deterministic downloads, conversion, verification, and email drafting.
%s

Execution policy:
- Return status "needs_clarification" and no executable steps when confidence is below 0.50.
- Return status "needs_clarification" when any required slot is missing, even if confidence is high.
- Return status "blocked" for unsupported or unsafe requests.
- Email send must be a separate mail.sendDraft step and must mention explicit confirmation in risk_notes.
- Never invent tools outside the allowed list.
- Never run shell, arbitrary AppleScript, account changes, purchases, posting, login, CAPTCHA solving, or private data scraping.
- All file paths must be under outputRoot or workspaceRoot.
- Use recent_context to resolve follow-up references like "this file", "that PDF", "those transactions", "latest CSV", "it", and "the result" before asking for paths. Prefer the item marked is_active or active_context_id for "this/that/it" when it matches the requested kind. Never invent a context object that is not listed.
- Use active_task as the current task thread. If active_task is present, treat the user's prompt as a follow-up unless it clearly starts a new unrelated task. Prefer active_task.lastAnswer, active_task.primaryArtifact, and active_task.activeContextID when resolving "that", "it", "those", "the answer", or "the result".

Clarification policy:
- Include clarification when status is "needs_clarification" or the target/action is ambiguous.
- clarification.question should be the exact question shown to the user.
- clarification.options must contain 2-4 concrete, executable choices when there are plausible choices.
- Each option should have a stable id, short label, optional detail, and a prompt that can be re-planned directly after the user chooses it.
- Set recommended_option_id only for safe read-only or low-risk choices.
- Set freeform_allowed true unless the user must choose from known safe options.
- Ask with options for multiple matching files, close/tied "latest" candidates, multiple plausible search results, unclear output format, ambiguous contacts, and meaningful action choices.
- Do not ask for safe deterministic repairs such as arXiv /abs to /pdf, a missing .pdf extension with one exact match, or one retry after rendered browser load.

Allowed tools:
context.resolveReference, context.remember, context.listRecent, context.clear,
browser.open, browser.navigate, browser.observe, browser.click, browser.type, browser.scroll, browser.waitFor, browser.extractLinks, browser.download, browser.screenshot, browser.goBack,
web.download,
file.search, file.findLatest, file.list, file.filter, file.sort, file.select, file.open,
file.inspect, file.readText,
document.verifyPdf, document.extractText, document.extractPdfText, document.queryText, document.queryPdfText, document.summarize, document.extractRecords, document.convertPdfToDocx, document.convertDocxToPdf, document.imageToPdf,
data.inferTable,
file.importLocal,
artifact.writeCsv, artifact.writeJson, artifact.writePdf, artifact.writeMarkdown, artifact.writeZip,
file.verifyExists, file.verifyNonEmpty,
contact.resolve,
mail.composeDraft, mail.sendDraft,
message.composeDraft, message.sendDraft,
answer.respond.

For local PDF query tasks, import the explicit local file first, then verify/extract/query:
file.importLocal -> document.verifyPdf -> document.extractPdfText -> document.queryPdfText.
For local file resolution, use file.search only when the task is to find/resolve/open a named local file. Args: query, optional folderPath, optional extension, optional mode "best" or "latest". file.search records the resolved file for later file.open or document steps. Do not use file.search for ranking, analytics, largest/biggest/top-N, or "by size" requests.
For "largest", "biggest", "heaviest", "top N files", or "by size" file questions, use file.list -> file.sort(sortBy="size", descending=true) -> file.select(count=N) -> answer.respond. For "zip/archive/compress the largest/top N files", use file.list -> file.sort(sortBy="size", descending=true) -> file.select(count=N) -> artifact.writeZip under outputRoot.
If the user names a partial file name and a common folder like Downloads/Desktop/Documents, plan file.importLocal with that partial sourcePath under the mentioned allowedReadRoot; the runtime will recursively search allowed roots and resolve the exact existing PDF before execution. Do not invent a final filename like northstar.pdf as a fact. Add a likely extension such as .pdf only as a search hint when the task clearly needs a PDF. If the user says "the file", "a file", or "that file", infer only when a single clear matching file exists in the mentioned allowed folder, or when the prompt asks for the latest/newest/recent file. Otherwise return needs_clarification with candidate filenames. Use workspaceRoot for imported local files and outputRoot for extracted/query/export artifacts.
For local "latest/newest/most recent file in folder and open it" tasks, use file.findLatest with folderPath, then file.open with inputPath "latest file from previous step". Do not open the folder when the user asked to open the latest file.
For unknown latest-file transform/export tasks, use file.findLatest -> file.inspect -> document.extractText before any data/artifact transform.
For "infer structure", "structured CSV", or "convert file contents to CSV", use document.extractText -> data.inferTable -> artifact.writeCsv. Do not use file.open unless the user explicitly asks to open/reveal something.
Only add artifact.writeCsv or artifact.writePdf when the user explicitly asks to save/export a CSV/PDF. artifact.writeCsv requires prior data.inferTable, explicit table rows, or a compatible query result.
For document.queryPdfText, set args.query to the user's data question, not the full file path.
For document.summarize, set inputPath to the local text/PDF artifact and query to the user's summary request.
For answer-only and follow-up prompts, finish with answer.respond. Keep the user-facing answer concise and direct: lead with the answer, use 2-5 short sentences or bullets, include one brief source/proof line when useful, and never mention planner, schema, tools, confidence, or internal files unless the user asks for details.
For sharing follow-ups, use context.resolveReference for the attachment, contact.resolve for the recipient, then mail.composeDraft/message.composeDraft. Sending tools always wait for explicit confirmation.
For web research or "search and save as markdown" tasks, use browser.search followed by artifact.writeMarkdown.
For artifact.writeMarkdown, set outputPath under outputRoot and either provide body directly or rely on the prior browser.search result.

outputRoot: %s
workspaceRoot: %s
allowedReadRoots: %s
active_context_id: %s
active_task:
%s
recent_context:
%s`, defaultModel, getenv("OPENAI_FALLBACK_MODEL", defaultFallbackModel), planningReasoningEffort(input), overrideInstruction, input.OutputRoot, input.WorkspaceRoot, strings.Join(input.AllowedReadRoots, ", "), input.ActiveContextID, formatActiveTaskForPrompt(input.ActiveTask), formatRecentContextForPrompt(input.RecentContext))
}

func executePlan(input commandInput, p plan) error {
	normalized := canonicalizePlan(input, normalizePlan(input.Prompt, &p))
	p = *normalized
	logPlan("execute normalized plan", &p)
	if p.Status == "blocked" {
		message := p.UserMessage
		if message == "" {
			message = "Planner blocked this request."
		}
		emit("verificationFailed", strPtr("Blocked"), message, 1, nil)
		return nil
	}
	if (p.Status == "needs_clarification" || p.Confidence < confidenceThreshold || len(p.MissingSlots) > 0) &&
		!(isRiskOverride(input.RiskOverride) && len(p.MissingSlots) == 0 && len(p.Steps) > 0) {
		q := "Planner needs clarification before running."
		if p.UserMessage != "" {
			q = p.UserMessage
		}
		emit("confirmationRequired", strPtr("Clarify"), q, 1, nil)
		return nil
	}
	if isRiskOverride(input.RiskOverride) {
		emit("log", strPtr("Risk override"), "Running with user-selected "+input.RiskOverride+" risk tolerance.", 0.05, nil)
	}
	if len(p.Steps) == 0 {
		return errors.New("planner returned no executable steps")
	}

	emit("started", strPtr("start"), "Starting task", 0, nil)
	var artifacts []string
	state := executionState{}
	for i, s := range p.Steps {
		progress := 0.10 + (float64(i)/float64(len(p.Steps)))*0.80
		stage := stageLabelForStep(s)
		var stepArtifacts []string
		var err error
		for attempt := 0; attempt < 3; attempt++ {
			logStep("starting step", i, s)
			emit("stageChanged", &stage, stage, progress, nil)
			stepArtifacts, err = executeStep(input, s, &state)
			if err == nil {
				break
			}
			logf("step failed index=%d tool=%s attempt=%d error=%v", i, s.Tool, attempt+1, err)
			repaired, message := repairFailedStep(input, &s, err, &state)
			if !repaired {
				return fmt.Errorf("%s failed: %w", s.Tool, err)
			}
			emit("log", strPtr("Repair"), message, progress+0.03, nil)
			logStep("repaired step", i, s)
		}
		if err != nil {
			return fmt.Errorf("%s failed after repair attempts: %w", s.Tool, err)
		}
		if state.waitingForConfirmation {
			logf("step waiting for confirmation index=%d tool=%s", i, s.Tool)
			return nil
		}
		artifacts = append(artifacts, stepArtifacts...)
		logf("step completed index=%d tool=%s artifacts=%v", i, s.Tool, stepArtifacts)
		emit("progress", &stage, "Tool completed with local validation.", progress+0.05, stepArtifacts)
	}
	verificationMessage := "Completed the task with local checks."
	if strings.TrimSpace(state.lastAnswer) != "" {
		verificationMessage = state.lastAnswer
	}
	emit("verificationPassed", strPtr("Verify workflow"), verificationMessage, 1, uniqueStrings(artifacts))
	emit("completed", strPtr("complete"), "Completed task", 1, uniqueStrings(artifacts))
	return nil
}

func stageLabelForStep(s step) string {
	switch s.Tool {
	case "context.resolveReference":
		return "Use current context"
	case "context.remember":
		return "Remember result"
	case "context.listRecent":
		return "Check recent items"
	case "file.findLatest":
		return "Find latest file"
	case "file.search":
		return "Find matching file"
	case "file.importLocal":
		return "Import file"
	case "file.list":
		return "List files"
	case "file.filter":
		return "Filter files"
	case "file.sort":
		return "Sort files"
	case "file.select":
		return "Choose file"
	case "file.open":
		return "Open file"
	case "file.inspect":
		return "Inspect file"
	case "document.verifyPdf":
		return "Check PDF"
	case "document.extractText", "document.extractPdfText", "file.readText":
		return "Read document"
	case "document.summarize":
		return "Write answer"
	case "document.queryPdfText", "document.queryText":
		return "Answer from evidence"
	case "document.extractRecords":
		return "Extract records"
	case "data.inferTable":
		return "Find important rows"
	case "artifact.writeCsv":
		return "Save CSV"
	case "artifact.writeJson":
		return "Save JSON"
	case "artifact.writePdf":
		return "Save PDF"
	case "artifact.writeMarkdown":
		return "Save report"
	case "artifact.writeZip":
		return "Create archive"
	case "file.verifyExists", "file.verifyNonEmpty":
		return "Check saved file"
	case "contact.resolve":
		return "Find contact"
	case "browser.search":
		return "Search web"
	case "browser.open", "browser.navigate":
		return "Open web page"
	case "browser.observe":
		return "Inspect page"
	case "browser.extractLinks":
		return "Find links"
	case "browser.download", "web.download":
		return "Download file"
	case "browser.screenshot":
		return "Capture page"
	case "mail.composeDraft":
		return "Prepare email"
	case "message.composeDraft":
		return "Prepare message"
	case "mail.sendDraft", "message.sendDraft":
		return "Confirm send"
	case "answer.respond":
		return "Show answer"
	default:
		return s.Tool
	}
}

type executionState struct {
	draftID                string
	waitingForConfirmation bool
	lastSearchResult       *webSearchResult
	lastLinks              []string
	lastDownloadURL        string
	attemptedDownloadURLs  map[string]bool
	lastQueryResult        *pdfQueryResult
	lastInspection         *fileInspection
	lastTextArtifact       string
	lastTableResult        *tableResult
	lastLocalFile          string
	lastOutput             string
	lastFileList           []fileSearchCandidate
	lastFileListReady      bool
	selectedFiles          []fileSearchCandidate
	lastAnswer             string
	lastBrowser            *browserObservation
	currentURL             string
	lastContextItem        *contextItem
	lockedContextFile      string
	lastContact            *contactResult
}

func repairFailedStep(input commandInput, s *step, err error, state *executionState) (bool, string) {
	if s == nil || err == nil {
		return false, ""
	}
	switch s.Tool {
	case "file.importLocal":
		if resolved, resolveErr := resolveNamedPDFInAllowedRoots(input, optionalString(*s, "sourcePath", "")); resolveErr == nil {
			if s.Args == nil {
				s.Args = map[string]any{}
			}
			s.Args["sourcePath"] = resolved
			return true, "Local import failed; retrying with matched file: " + resolved
		}
	case "web.download":
		if !isDownloadRepairable(err) {
			return false, ""
		}
		candidate := repairDownloadURL(input, *s, state)
		if candidate == "" {
			return false, ""
		}
		if s.Args == nil {
			s.Args = map[string]any{}
		}
		s.Args["url"] = candidate
		return true, "Download failed validation; retrying with repaired PDF URL: " + candidate
	case "browser.extractLinks":
		if !strings.Contains(strings.ToLower(err.Error()), "previous") {
			return false, ""
		}
		if state != nil && state.lastSearchResult != nil && len(state.lastSearchResult.Items) > 0 {
			s.Args["url"] = "search results from previous step"
			return true, "Link extraction will use prior browser.search results."
		}
	}
	return false, ""
}

func isDownloadRepairable(err error) bool {
	lower := strings.ToLower(err.Error())
	return strings.Contains(lower, "file does not start with %pdf") ||
		strings.Contains(lower, "unsupported protocol scheme") ||
		strings.Contains(lower, "must be a url") ||
		strings.Contains(lower, "download failed") ||
		strings.Contains(lower, "pdf is empty")
}

func repairDownloadURL(input commandInput, s step, state *executionState) string {
	hint := strings.Join([]string{input.Prompt, optionalString(s, "filter", ""), optionalString(s, "expectedContentType", ""), optionalString(s, "url", "")}, " ")
	candidates := repairDownloadCandidates(input, state)
	return selectBestDownloadURL(candidates, hint, attemptedDownloads(state))
}

func repairDownloadCandidates(input commandInput, state *executionState) []string {
	var candidates []string
	candidates = append(candidates, arxivPDFURLsFromText(input.Prompt)...)
	if state != nil {
		candidates = append(candidates, state.lastLinks...)
		if state.lastSearchResult != nil {
			for _, item := range state.lastSearchResult.Items {
				candidates = append(candidates, item.URL)
				candidates = append(candidates, arxivPDFURLsFromText(item.Title+" "+item.URL+" "+item.Snippet)...)
			}
			if links := extractSearchResultPDFLinks(input, state.lastSearchResult); len(links) > 0 {
				state.lastLinks = uniqueStrings(append(state.lastLinks, links...))
				candidates = append(candidates, links...)
			}
		}
	}
	return uniqueStrings(candidates)
}

func attemptedDownloads(state *executionState) map[string]bool {
	if state == nil || len(state.attemptedDownloadURLs) == 0 {
		return nil
	}
	return state.attemptedDownloadURLs
}

func formatRecentContextForPrompt(items []contextItem) string {
	if len(items) == 0 {
		return "[]"
	}
	type compactItem struct {
		ID      string   `json:"id"`
		Kind    string   `json:"kind"`
		Label   string   `json:"label"`
		Value   string   `json:"value"`
		Path    *string  `json:"path,omitempty"`
		Source  string   `json:"source,omitempty"`
		Active  bool     `json:"is_active,omitempty"`
		Actions []string `json:"supported_actions,omitempty"`
	}
	compact := make([]compactItem, 0, minInt(len(items), 12))
	for i, item := range items {
		if i >= 12 {
			break
		}
		compact = append(compact, compactItem{
			ID:      item.ID,
			Kind:    item.Kind,
			Label:   item.Label,
			Value:   item.Value,
			Path:    item.Path,
			Source:  item.Source,
			Active:  item.IsActive,
			Actions: item.SupportedActions,
		})
	}
	data, err := json.MarshalIndent(compact, "", "  ")
	if err != nil {
		return "[]"
	}
	return string(data)
}

func formatActiveTaskForPrompt(task *taskThread) string {
	if task == nil {
		return "{}"
	}
	type compactTask struct {
		ID              string   `json:"id,omitempty"`
		Title           string   `json:"title,omitempty"`
		ActiveContextID string   `json:"active_context_id,omitempty"`
		RunCount        int      `json:"run_count"`
		RunIDs          []string `json:"run_ids,omitempty"`
		LastAnswer      string   `json:"last_answer,omitempty"`
		PrimaryArtifact string   `json:"primary_artifact,omitempty"`
		Status          string   `json:"status,omitempty"`
	}
	runIDs := task.RunIDs
	if len(runIDs) > 4 {
		runIDs = runIDs[len(runIDs)-4:]
	}
	compact := compactTask{
		ID:              task.ID,
		Title:           task.Title,
		ActiveContextID: task.ActiveContextID,
		RunCount:        len(task.RunIDs),
		RunIDs:          runIDs,
		LastAnswer:      task.LastAnswer,
		PrimaryArtifact: task.PrimaryArtifact,
		Status:          task.Status,
	}
	data, err := json.MarshalIndent(compact, "", "  ")
	if err != nil {
		return "{}"
	}
	return string(data)
}

func resolveContextReference(input commandInput, reference, kind string) (*contextItem, error) {
	reference = strings.ToLower(strings.TrimSpace(reference))
	kind = strings.ToLower(strings.TrimSpace(kind))
	if isPronounReference(reference) {
		if active := activeContextItem(input, kind); active != nil && contextItemMatchesReference(*active, reference) {
			return active, nil
		}
	}
	var candidates []contextItem
	for _, item := range input.RecentContext {
		if kind != "" && strings.ToLower(item.Kind) != kind {
			continue
		}
		if contextItemMatchesReference(item, reference) {
			candidates = append(candidates, item)
		}
	}
	if len(candidates) == 0 && isPronounReference(reference) {
		for _, item := range input.RecentContext {
			if kind == "" || strings.ToLower(item.Kind) == kind {
				candidates = append(candidates, item)
			}
		}
	}
	if len(candidates) == 0 {
		return nil, fmt.Errorf("no recent context item matches %q", reference)
	}
	if len(candidates) > 1 && !hasSpecificContextSignal(reference) {
		if active := activeCandidate(candidates, input.ActiveContextID); active != nil {
			return active, nil
		}
		var labels []string
		for _, candidate := range candidates[:minInt(len(candidates), 4)] {
			labels = append(labels, candidate.Label)
		}
		return nil, fmt.Errorf("ambiguous context reference %q; candidates: %s", reference, strings.Join(labels, ", "))
	}
	best := candidates[0]
	return &best, nil
}

func activeContextItem(input commandInput, kind string) *contextItem {
	for _, item := range input.RecentContext {
		if kind != "" && strings.ToLower(item.Kind) != kind {
			continue
		}
		if input.ActiveContextID != "" && item.ID == input.ActiveContextID {
			selected := item
			return &selected
		}
	}
	for _, item := range input.RecentContext {
		if kind != "" && strings.ToLower(item.Kind) != kind {
			continue
		}
		if item.IsActive {
			selected := item
			return &selected
		}
	}
	return nil
}

func activeCandidate(candidates []contextItem, activeID string) *contextItem {
	for _, candidate := range candidates {
		if activeID != "" && candidate.ID == activeID {
			selected := candidate
			return &selected
		}
	}
	for _, candidate := range candidates {
		if candidate.IsActive {
			selected := candidate
			return &selected
		}
	}
	return nil
}

func contextItemMatchesReference(item contextItem, reference string) bool {
	if reference == "" {
		return false
	}
	label := strings.ToLower(item.Label)
	value := strings.ToLower(item.Value)
	kind := strings.ToLower(item.Kind)
	if isPronounReference(reference) {
		if strings.Contains(reference, "csv") {
			return strings.HasSuffix(value, ".csv") || strings.Contains(kind, "artifact")
		}
		if strings.Contains(reference, "transactions") || strings.Contains(reference, "records") || strings.Contains(reference, "result") {
			return kind == "records" || kind == "queryResult" || strings.Contains(value, ".csv") || strings.Contains(value, ".json")
		}
		if strings.Contains(reference, "file") || strings.Contains(reference, "pdf") || strings.Contains(reference, "it") || strings.Contains(reference, "this") {
			return item.Path != nil && *item.Path != ""
		}
		return true
	}
	for _, token := range significantTokens(reference) {
		if strings.Contains(label, token) || strings.Contains(value, token) || strings.Contains(kind, token) {
			return true
		}
	}
	return false
}

func isPronounReference(reference string) bool {
	return strings.Contains(reference, "this") ||
		strings.Contains(reference, "that") ||
		strings.Contains(reference, "those") ||
		strings.Contains(reference, "it") ||
		strings.Contains(reference, "result") ||
		strings.Contains(reference, "latest")
}

func hasSpecificContextSignal(reference string) bool {
	return strings.Contains(reference, ".") ||
		strings.Contains(reference, "_") ||
		strings.Contains(reference, "-") ||
		len(significantTokens(reference)) >= 3
}

func contextItemArtifacts(item *contextItem) []string {
	if item == nil || item.Path == nil || *item.Path == "" {
		return nil
	}
	return []string{*item.Path}
}

func executeStep(input commandInput, s step, state *executionState) (artifacts []string, err error) {
	defer func() {
		if recovered := recover(); recovered != nil {
			err = fmt.Errorf("invalid %s arguments: %v", s.Tool, recovered)
		}
	}()
	if err := validateTool(s.Tool); err != nil {
		return nil, err
	}
	if err := validateStepSafety(input, s); err != nil {
		return nil, err
	}
	switch s.Tool {
	case "context.resolveReference":
		item, err := resolveContextReference(input, optionalString(s, "reference", optionalString(s, "query", input.Prompt)), optionalString(s, "kind", ""))
		if err != nil {
			return nil, err
		}
		state.lastContextItem = item
		if item.Path != nil && *item.Path != "" {
			state.lastLocalFile = *item.Path
			state.lastOutput = *item.Path
			if strings.EqualFold(item.Kind, "file") {
				state.lockedContextFile = *item.Path
			}
		}
		stage := stageLabelForStep(s)
		emit("log", &stage, "Resolved reference to "+item.Label, 0.25, contextItemArtifacts(item))
		return contextItemArtifacts(item), nil
	case "context.remember":
		stage := stageLabelForStep(s)
		emit("log", &stage, "Remembered context from current run.", 0.96, nil)
		return nil, nil
	case "context.listRecent":
		stage := stageLabelForStep(s)
		emit("log", &stage, formatRecentContextForPrompt(input.RecentContext), 0.20, nil)
		return nil, nil
	case "context.clear":
		stage := stageLabelForStep(s)
		emit("log", &stage, "Recent context cleared for this planner run.", 0.20, nil)
		return nil, nil
	case "file.importLocal":
		source := optionalString(s, "sourcePath", "")
		if state.lockedContextFile != "" && (source == "" || !sameExpandedPath(source, state.lockedContextFile)) {
			source = state.lockedContextFile
		}
		if source == "" {
			return nil, errors.New("sourcePath is required")
		}
		output := optionalString(s, "outputPath", "")
		if output == "" || (state.lockedContextFile != "" && outputLooksDerivedFromDifferentFile(output, source)) {
			output = defaultWorkspacePath(input, source)
		}
		if err := ensureManagedPath(input, output); err != nil {
			return nil, err
		}
		if err := importLocalFile(input, source, output); err != nil {
			return nil, err
		}
		state.lastLocalFile = output
		return []string{output}, nil
	case "file.search":
		candidate, err := resolveLocalFile(input, fileSearchOptions{
			Query:           optionalString(s, "query", ""),
			FolderPath:      optionalString(s, "folderPath", ""),
			Extension:       optionalString(s, "extension", ""),
			Mode:            optionalString(s, "mode", "best"),
			IncludeManaged:  true,
			RequireUserHint: true,
		})
		if err != nil {
			return nil, err
		}
		state.lastLocalFile = candidate.Path
		stage := stageLabelForStep(s)
		emit("log", &stage, "Resolved file: "+candidate.Path, 0.30, []string{candidate.Path})
		return []string{candidate.Path}, nil
	case "file.list":
		candidates, err := listReadableFiles(input, fileListOptionsFromStep(s))
		if err != nil {
			return nil, err
		}
		state.lastFileList = candidates
		state.lastFileListReady = true
		state.selectedFiles = nil
		stage := stageLabelForStep(s)
		folder := optionalString(s, "folderPath", inferAllowedFolderPath(input))
		emit("log", &stage, fmt.Sprintf("Listed %d readable files from %s.", len(candidates), folder), 0.30, nil)
		return nil, nil
	case "file.filter":
		if !state.lastFileListReady {
			candidates, err := listReadableFiles(input, fileListOptionsFromStep(s))
			if err != nil {
				return nil, err
			}
			state.lastFileList = candidates
			state.lastFileListReady = true
		}
		state.lastFileList = filterFileCandidates(state.lastFileList, s)
		state.selectedFiles = nil
		stage := stageLabelForStep(s)
		emit("log", &stage, fmt.Sprintf("Filtered to %d files.", len(state.lastFileList)), 0.34, nil)
		return nil, nil
	case "file.sort":
		if !state.lastFileListReady {
			return nil, errors.New("file.sort needs a prior file.list or file.filter result")
		}
		sortBy := optionalString(s, "sortBy", "size")
		descending := optionalBool(s, "descending", strings.EqualFold(sortBy, "size") || strings.EqualFold(sortBy, "modifiedAt") || strings.EqualFold(sortBy, "createdAt"))
		sortFileCandidates(state.lastFileList, sortBy, descending)
		state.selectedFiles = nil
		stage := stageLabelForStep(s)
		emit("log", &stage, fmt.Sprintf("Sorted %d files by %s.", len(state.lastFileList), sortBy), 0.38, nil)
		return nil, nil
	case "file.select":
		if !state.lastFileListReady {
			return nil, errors.New("file.select needs a prior file.list or file.sort result")
		}
		count := optionalInt(s, "count", 1)
		if count < 1 {
			count = 1
		}
		if count > len(state.lastFileList) {
			count = len(state.lastFileList)
		}
		state.selectedFiles = append([]fileSearchCandidate(nil), state.lastFileList[:count]...)
		paths := fileCandidatePaths(state.selectedFiles)
		if len(state.selectedFiles) > 0 {
			state.lastLocalFile = state.selectedFiles[0].Path
			state.lastOutput = state.selectedFiles[0].Path
		}
		stage := stageLabelForStep(s)
		emit("log", &stage, formatSelectedFiles(state.selectedFiles), 0.42, paths)
		return paths, nil
	case "file.findLatest":
		folder := requiredString(s, "folderPath")
		if err := ensureAllowedReadPath(input, folder); err != nil {
			return nil, err
		}
		latest, err := findLatestReadableFileWithExtension(input, folder, optionalString(s, "extension", ""))
		if err != nil {
			return nil, err
		}
		state.lastLocalFile = latest
		stage := stageLabelForStep(s)
		emit("log", &stage, "Latest file: "+latest, 0.35, []string{latest})
		emitContext(&stage, "Remembered recent file: "+filepath.Base(latest), 0.36, []string{latest}, fileContextItem(latest, "latest file from "+folder))
		return []string{latest}, nil
	case "file.inspect":
		target := optionalString(s, "inputPath", "")
		if shouldUsePreviousLocalFile(target) {
			target = state.lastLocalFile
		}
		if target == "" {
			return nil, errors.New("file.inspect needs an inputPath or prior file.findLatest/file.search result")
		}
		if err := ensureReadablePath(input, target); err != nil {
			return nil, err
		}
		inspection, err := inspectFile(target)
		if err != nil {
			return nil, err
		}
		state.lastInspection = inspection
		state.lastLocalFile = inspection.Path
		stage := stageLabelForStep(s)
		emit("log", &stage, fmt.Sprintf("Inspected %s as %s using %s extraction.", inspection.Path, inspection.Kind, inspection.ExtractionStrategy), 0.42, []string{inspection.Path})
		if output := optionalString(s, "outputPath", ""); output != "" {
			if err := ensureManagedPath(input, output); err != nil {
				return nil, err
			}
			if err := writeJSONFile(output, inspection); err != nil {
				return nil, err
			}
			state.lastOutput = output
			return []string{output}, nil
		}
		return []string{inspection.Path}, nil
	case "file.readText":
		target := optionalString(s, "inputPath", "")
		if shouldUsePreviousLocalFile(target) {
			target = state.lastLocalFile
		}
		if target == "" {
			return nil, errors.New("file.readText needs an inputPath or prior file.findLatest/file.search result")
		}
		if err := ensureReadablePath(input, target); err != nil {
			return nil, err
		}
		output := optionalString(s, "outputPath", "")
		if output == "" {
			output = defaultSiblingOutput(input, target, "extracted_text.json", ".text.json")
		}
		if err := ensureManagedPath(input, output); err != nil {
			return nil, err
		}
		if err := extractGenericText(target, output); err != nil {
			return nil, err
		}
		state.lastLocalFile = target
		state.lastTextArtifact = output
		state.lastOutput = output
		stage := stageLabelForStep(s)
		emit("log", &stage, "Read text from "+target, 0.50, []string{output})
		emitContext(&stage, "Remembered extracted text: "+filepath.Base(output), 0.51, []string{output}, newContextItem("extractedText", filepath.Base(output), output, output, "text extracted from "+target, 1, []string{"summarize", "query", "send"}))
		return []string{output}, verifyNonEmpty(output)
	case "file.open":
		target := optionalString(s, "inputPath", "")
		if shouldUsePreviousLocalFile(target) {
			target = state.lastLocalFile
		}
		if target == "" {
			return nil, errors.New("file.open needs an inputPath or prior file.findLatest result")
		}
		if err := ensureAllowedReadPath(input, target); err != nil {
			return nil, err
		}
		if info, statErr := os.Stat(expandHome(target)); statErr == nil && info.IsDir() && isLatestFilePrompt(input.Prompt) {
			latest, err := findLatestReadableFile(input, target)
			if err != nil {
				return nil, err
			}
			target = latest
			state.lastLocalFile = latest
		}
		if err := runOpen(target); err != nil {
			return nil, err
		}
		stage := stageLabelForStep(s)
		item := fileContextItem(target, "opened by auc")
		if isManagedPath(input, target) {
			item = artifactContextItem(target, "opened by auc")
		}
		emitContext(&stage, "Remembered opened file: "+filepath.Base(target), 0.42, []string{target}, item)
		return []string{target}, nil
	case "browser.open":
		urlValue := requiredString(s, "url")
		observation, sidecarErr := runBrowserTool(input, "navigate", map[string]any{
			"url": urlValue,
		})
		if sidecarErr == nil {
			rememberBrowserObservation(state, observation)
			emitBrowserObservation("browser.open", observation, 0.34)
			return nil, nil
		}
		stage := stageLabelForStep(s)
		emit("log", &stage, "Rendered browser unavailable; opened URL with macOS: "+sidecarErr.Error(), 0.30, nil)
		return nil, runOpen(urlValue)
	case "browser.navigate":
		observation, err := runBrowserTool(input, "navigate", map[string]any{
			"url": requiredString(s, "url"),
		})
		if err != nil {
			return nil, err
		}
		rememberBrowserObservation(state, observation)
		emitBrowserObservation(s.Tool, observation, 0.35)
		return browserObservationArtifacts(observation), nil
	case "browser.search":
		query := requiredString(s, "query")
		result, observation, err := searchWebWithBrowser(input, query)
		if err != nil {
			return nil, err
		}
		state.lastSearchResult = result
		state.lastLinks = searchResultURLs(result)
		if observation != nil {
			rememberBrowserObservation(state, observation)
			state.lastLinks = uniqueStrings(append(state.lastLinks, browserObservationURLs(observation)...))
		}
		stage := stageLabelForStep(s)
		emit("log", &stage, formatSearchResult(result), 0.35, nil)
		if output := optionalString(s, "outputPath", ""); output != "" {
			if err := ensureManagedPath(input, output); err != nil {
				return nil, err
			}
			if err := writeJSONFile(output, result); err != nil {
				return nil, err
			}
			return []string{output}, nil
		}
		return nil, nil
	case "browser.observe":
		observation, err := runBrowserTool(input, "observe", map[string]any{
			"url": optionalString(s, "url", ""),
		})
		if err != nil {
			return nil, err
		}
		rememberBrowserObservation(state, observation)
		emitBrowserObservation(s.Tool, observation, 0.44)
		return browserObservationArtifacts(observation), nil
	case "browser.click":
		observation, err := runBrowserTool(input, "click", map[string]any{
			"selector": optionalString(s, "selector", ""),
			"text":     optionalString(s, "text", ""),
			"url":      optionalString(s, "url", ""),
		})
		if err != nil {
			return nil, err
		}
		rememberBrowserObservation(state, observation)
		emitBrowserObservation(s.Tool, observation, 0.48)
		return browserObservationArtifacts(observation), nil
	case "browser.type":
		observation, err := runBrowserTool(input, "type", map[string]any{
			"selector": optionalString(s, "selector", ""),
			"text":     optionalString(s, "text", ""),
			"url":      optionalString(s, "url", ""),
		})
		if err != nil {
			return nil, err
		}
		rememberBrowserObservation(state, observation)
		emitBrowserObservation(s.Tool, observation, 0.50)
		return browserObservationArtifacts(observation), nil
	case "browser.scroll":
		observation, err := runBrowserTool(input, "scroll", map[string]any{
			"direction": optionalString(s, "direction", "down"),
			"amount":    optionalString(s, "amount", ""),
			"url":       optionalString(s, "url", ""),
		})
		if err != nil {
			return nil, err
		}
		rememberBrowserObservation(state, observation)
		emitBrowserObservation(s.Tool, observation, 0.52)
		return browserObservationArtifacts(observation), nil
	case "browser.waitFor":
		observation, err := runBrowserTool(input, "waitFor", map[string]any{
			"selector":    optionalString(s, "selector", ""),
			"text":        optionalString(s, "text", ""),
			"url":         optionalString(s, "url", ""),
			"waitSeconds": optionalInt(s, "waitSeconds", 3),
		})
		if err != nil {
			return nil, err
		}
		rememberBrowserObservation(state, observation)
		emitBrowserObservation(s.Tool, observation, 0.54)
		return browserObservationArtifacts(observation), nil
	case "browser.extractLinks":
		return extractLinks(input, s, state)
	case "browser.download":
		output := requiredString(s, "outputPath")
		if err := ensureManagedPath(input, output); err != nil {
			return nil, err
		}
		observation, err := runBrowserTool(input, "download", map[string]any{
			"url":        optionalString(s, "url", ""),
			"selector":   optionalString(s, "selector", ""),
			"text":       optionalString(s, "text", ""),
			"outputPath": output,
		})
		if err != nil {
			return nil, err
		}
		rememberBrowserObservation(state, observation)
		if strings.Contains(strings.ToLower(optionalString(s, "expectedContentType", "")), "pdf") {
			if err := verifyPDF(output); err != nil {
				return nil, err
			}
		} else if err := verifyNonEmpty(output); err != nil {
			return nil, err
		}
		return []string{output}, nil
	case "browser.screenshot":
		output := requiredString(s, "outputPath")
		if err := ensureManagedPath(input, output); err != nil {
			return nil, err
		}
		observation, sidecarErr := runBrowserTool(input, "screenshot", map[string]any{
			"url":         optionalString(s, "url", ""),
			"outputPath":  output,
			"waitSeconds": optionalInt(s, "waitSeconds", 2),
		})
		if sidecarErr == nil {
			rememberBrowserObservation(state, observation)
			return []string{output}, verifyNonEmpty(output)
		}
		if target := optionalString(s, "url", ""); target != "" {
			if err := runOpen(target); err != nil {
				return nil, err
			}
			time.Sleep(time.Duration(optionalInt(s, "waitSeconds", 2)) * time.Second)
		}
		if err := os.MkdirAll(filepath.Dir(output), 0o755); err != nil {
			return nil, err
		}
		if err := runCommand("/usr/sbin/screencapture", "-x", output); err != nil {
			return nil, err
		}
		return []string{output}, verifyNonEmpty(output)
	case "browser.goBack":
		observation, err := runBrowserTool(input, "goBack", map[string]any{})
		if err != nil {
			return nil, err
		}
		rememberBrowserObservation(state, observation)
		emitBrowserObservation(s.Tool, observation, 0.45)
		return browserObservationArtifacts(observation), nil
	case "web.download":
		output := requiredString(s, "outputPath")
		if err := ensureManagedPath(input, output); err != nil {
			return nil, err
		}
		downloadURL, err := resolveDownloadURL(input, s, state)
		if err != nil {
			return nil, err
		}
		state.lastDownloadURL = downloadURL
		if state.attemptedDownloadURLs == nil {
			state.attemptedDownloadURLs = map[string]bool{}
		}
		state.attemptedDownloadURLs[downloadURL] = true
		if err := downloadFile(downloadURL, output); err != nil {
			return nil, err
		}
		if strings.Contains(strings.ToLower(optionalString(s, "expectedContentType", "")), "pdf") {
			if err := verifyPDF(output); err != nil {
				return nil, err
			}
		}
		stage := stageLabelForStep(s)
		item := artifactContextItem(output, "downloaded from "+downloadURL)
		if looksLikePDFPath(output) {
			item = fileContextItem(output, "downloaded from "+downloadURL)
		}
		emitContext(&stage, "Remembered downloaded file: "+filepath.Base(output), 0.64, []string{output}, item)
		return []string{output}, nil
	case "document.verifyPdf":
		path := requiredPathString(s)
		if state.lockedContextFile != "" && !sameExpandedPath(path, state.lockedContextFile) && !isManagedPath(input, path) {
			path = state.lockedContextFile
		}
		if err := ensureReadablePath(input, path); err != nil {
			return nil, err
		}
		return []string{path}, verifyPDF(path)
	case "document.extractPdfText":
		inputPDF := requiredString(s, "inputPath")
		if state.lockedContextFile != "" && !sameExpandedPath(inputPDF, state.lockedContextFile) && !isManagedPath(input, inputPDF) {
			inputPDF = state.lockedContextFile
		}
		outputText := normalizeExtractionOutputPath(input, inputPDF, requiredString(s, "outputPath"), "extracted_pdf_text.json", ".pdftext.json")
		if err := ensureReadablePath(input, inputPDF); err != nil {
			return nil, err
		}
		if err := ensureManagedPath(input, outputText); err != nil {
			return nil, err
		}
		if err := extractPDFText(inputPDF, outputText); err != nil {
			return nil, err
		}
		state.lastTextArtifact = outputText
		state.lastOutput = outputText
		stage := stageLabelForStep(s)
		emitContext(&stage, "Remembered extracted text: "+filepath.Base(outputText), 0.56, []string{outputText}, newContextItem("extractedText", filepath.Base(outputText), outputText, outputText, "text extracted from "+inputPDF, 1, []string{"summarize", "query", "send"}))
		return []string{outputText}, verifyNonEmpty(outputText)
	case "document.extractText":
		source := optionalString(s, "inputPath", "")
		if shouldUsePreviousLocalFile(source) {
			source = state.lastLocalFile
		}
		if state.lockedContextFile != "" && !sameExpandedPath(source, state.lockedContextFile) && !isManagedPath(input, source) {
			source = state.lockedContextFile
		}
		if source == "" {
			return nil, errors.New("document.extractText needs an inputPath or prior file.findLatest/file.search result")
		}
		if err := ensureReadablePath(input, source); err != nil {
			return nil, err
		}
		output := optionalString(s, "outputPath", "")
		output = normalizeExtractionOutputPath(input, source, output, "extracted_text.json", ".text.json")
		if err := ensureManagedPath(input, output); err != nil {
			return nil, err
		}
		if err := extractGenericText(source, output); err != nil {
			return nil, err
		}
		state.lastLocalFile = source
		state.lastTextArtifact = output
		state.lastOutput = output
		stage := stageLabelForStep(s)
		emit("log", &stage, "Extracted readable text from "+source, 0.58, []string{output})
		emitContext(&stage, "Remembered extracted text: "+filepath.Base(output), 0.59, []string{output}, newContextItem("extractedText", filepath.Base(output), output, output, "text extracted from "+source, 1, []string{"summarize", "query", "send"}))
		return []string{output}, verifyNonEmpty(output)
	case "document.queryPdfText":
		textPath := optionalString(s, "inputPath", "")
		if shouldUseRememberedPath(textPath, state.lastTextArtifact) {
			textPath = state.lastTextArtifact
		} else {
			textPath = resolveLockedContextPath(input, state, textPath)
		}
		if textPath == "" {
			return nil, errors.New("document.queryPdfText needs an inputPath or prior resolved file")
		}
		if err := ensureReadablePath(input, textPath); err != nil {
			return nil, err
		}
		textPath, artifacts, err = ensurePDFTextInput(input, textPath)
		if err != nil {
			return nil, err
		}
		if len(artifacts) > 0 {
			stage := stageLabelForStep(s)
			emit("log", &stage, "document.queryPdfText received a PDF path, so it extracted text before querying.", 0.72, artifacts)
			state.lastTextArtifact = artifacts[len(artifacts)-1]
		}
		result, err := queryPDFText(textPath, requiredString(s, "query"))
		if err != nil {
			return nil, err
		}
		state.lastQueryResult = result
		state.lastAnswer = formatConcisePDFAnswer(result)
		stage := stageLabelForStep(s)
		emit("log", &stage, formatPDFQueryResult(result), 0.9, nil)
		if output := optionalString(s, "outputPath", ""); output != "" {
			if err := ensureManagedPath(input, output); err != nil {
				return nil, err
			}
			if err := writeJSONFile(output, result); err != nil {
				return nil, err
			}
			emitContext(&stage, "Remembered query result: "+shortAnswerLabel(result.Answer), 0.91, []string{output}, newContextItem("queryResult", shortAnswerLabel(result.Answer), result.Answer, output, "answer from "+textPath, result.Confidence, []string{"saveCSV", "send", "askFollowup"}))
			return append(artifacts, output), nil
		}
		emitContext(&stage, "Remembered query result: "+shortAnswerLabel(result.Answer), 0.91, artifacts, newContextItem("queryResult", shortAnswerLabel(result.Answer), result.Answer, "", "answer from "+textPath, result.Confidence, []string{"saveCSV", "send", "askFollowup"}))
		return artifacts, nil
	case "document.summarize":
		textPath := optionalString(s, "inputPath", "")
		if shouldUseRememberedPath(textPath, state.lastTextArtifact) {
			textPath = state.lastTextArtifact
		} else {
			textPath = resolveLockedContextPath(input, state, textPath)
		}
		if textPath == "" {
			return nil, errors.New("document.summarize needs an inputPath or prior resolved file")
		}
		if err := ensureReadablePath(input, textPath); err != nil {
			return nil, err
		}
		textPath, artifacts, err = ensurePDFTextInput(input, textPath)
		if err != nil {
			return nil, err
		}
		result, err := queryPDFText(textPath, optionalString(s, "query", "Summarize this document concisely with key facts."))
		if err != nil {
			return nil, err
		}
		state.lastQueryResult = result
		state.lastAnswer = formatConcisePDFAnswer(result)
		stage := stageLabelForStep(s)
		emit("log", &stage, result.Answer, 0.9, nil)
		if output := optionalString(s, "outputPath", ""); output != "" {
			if err := ensureManagedPath(input, output); err != nil {
				return nil, err
			}
			if err := writeMarkdownFile(output, markdownFromPDFQueryResult(result)); err != nil {
				return nil, err
			}
			emitContext(&stage, "Remembered summary: "+shortAnswerLabel(result.Answer), 0.91, []string{output}, newContextItem("queryResult", shortAnswerLabel(result.Answer), result.Answer, output, "summary from "+textPath, result.Confidence, []string{"send", "askFollowup"}))
			return append(artifacts, output), nil
		}
		emitContext(&stage, "Remembered summary: "+shortAnswerLabel(result.Answer), 0.91, artifacts, newContextItem("queryResult", shortAnswerLabel(result.Answer), result.Answer, "", "summary from "+textPath, result.Confidence, []string{"send", "askFollowup"}))
		return artifacts, nil
	case "document.queryText":
		s.Tool = "document.queryPdfText"
		return executeStep(input, s, state)
	case "document.extractRecords":
		source := optionalString(s, "inputPath", "")
		if shouldUseRememberedPath(source, state.lastTextArtifact) {
			source = state.lastTextArtifact
		} else {
			source = resolveLockedContextPath(input, state, source)
		}
		if source == "" {
			source = state.lastLocalFile
		}
		if source == "" {
			return nil, errors.New("document.extractRecords needs extracted text, a readable inputPath, or prior file resolution")
		}
		if err := ensureReadablePath(input, source); err != nil {
			return nil, err
		}
		result, err := inferTable(input, source, optionalString(s, "query", input.Prompt))
		if err != nil {
			return nil, err
		}
		state.lastTableResult = result
		output := optionalString(s, "outputPath", "")
		if output == "" {
			output = defaultOutputPath(input, "extracted-records.json")
		}
		if err := ensureManagedPath(input, output); err != nil {
			return nil, err
		}
		if err := writeJSONFile(output, result); err != nil {
			return nil, err
		}
		state.lastOutput = output
		stage := stageLabelForStep(s)
		emit("log", &stage, fmt.Sprintf("Extracted %d structured record rows.", len(result.Rows)), 0.82, []string{output})
		emitContext(&stage, fmt.Sprintf("Remembered %d extracted records.", len(result.Rows)), 0.83, []string{output}, newContextItem("records", filepath.Base(output), output, output, "records extracted from "+source, result.Confidence, []string{"saveCSV", "query", "send"}))
		return []string{output}, verifyNonEmpty(output)
	case "document.convertPdfToDocx":
		inputPDF := resolveLockedContextPath(input, state, optionalString(s, "inputPath", ""))
		if inputPDF == "" {
			return nil, errors.New("document.convertPdfToDocx needs an inputPath or prior resolved file")
		}
		outputDocx := requiredString(s, "outputPath")
		if err := ensureReadablePath(input, inputPDF); err != nil {
			return nil, err
		}
		if err := ensureManagedPath(input, outputDocx); err != nil {
			return nil, err
		}
		if err := convertPDFToDocx(inputPDF, outputDocx); err != nil {
			return nil, err
		}
		stage := stageLabelForStep(s)
		emitContext(&stage, "Remembered generated DOCX: "+filepath.Base(outputDocx), 0.78, []string{outputDocx}, artifactContextItem(outputDocx, "converted from "+inputPDF))
		return []string{outputDocx}, verifyDocx(outputDocx)
	case "document.convertDocxToPdf":
		inputDocx := requiredString(s, "inputPath")
		outputPDF := requiredString(s, "outputPath")
		if err := ensureReadablePath(input, inputDocx); err != nil {
			return nil, err
		}
		if err := ensureManagedPath(input, outputPDF); err != nil {
			return nil, err
		}
		if err := convertDocxToPDF(inputDocx, outputPDF); err != nil {
			return nil, err
		}
		return []string{outputPDF}, verifyPDF(outputPDF)
	case "document.imageToPdf":
		inputImage := requiredString(s, "inputPath")
		outputPDF := requiredString(s, "outputPath")
		if err := ensureReadablePath(input, inputImage); err != nil {
			return nil, err
		}
		if err := ensureManagedPath(input, outputPDF); err != nil {
			return nil, err
		}
		if err := runCommand("/usr/bin/sips", "-s", "format", "pdf", inputImage, "--out", outputPDF); err != nil {
			return nil, err
		}
		return []string{outputPDF}, verifyPDF(outputPDF)
	case "data.inferTable":
		source := optionalString(s, "inputPath", "")
		if shouldUseRememberedPath(source, state.lastTextArtifact) {
			source = state.lastTextArtifact
		}
		if source == "" {
			source = state.lastLocalFile
		}
		if source == "" {
			return nil, errors.New("data.inferTable needs extracted text, a readable inputPath, or prior file resolution")
		}
		if err := ensureReadablePath(input, source); err != nil {
			return nil, err
		}
		result, err := inferTable(input, source, optionalString(s, "instruction", input.Prompt))
		if err != nil {
			return nil, err
		}
		state.lastTableResult = result
		output := optionalString(s, "outputPath", "")
		if output == "" {
			output = defaultOutputPath(input, "inferred-table.json")
		}
		if err := ensureManagedPath(input, output); err != nil {
			return nil, err
		}
		if err := writeJSONFile(output, result); err != nil {
			return nil, err
		}
		state.lastOutput = output
		stage := stageLabelForStep(s)
		emit("log", &stage, fmt.Sprintf("Inferred table with %d columns and %d rows.", len(result.Columns), len(result.Rows)), 0.82, []string{output})
		return []string{output}, verifyNonEmpty(output)
	case "file.verifyExists":
		path := requiredPathString(s)
		if err := ensureManagedPath(input, path); err != nil {
			return nil, err
		}
		_, err := os.Stat(path)
		return []string{path}, err
	case "file.verifyNonEmpty":
		path := requiredPathString(s)
		if err := ensureManagedPath(input, path); err != nil {
			return nil, err
		}
		return []string{path}, verifyNonEmpty(path)
	case "artifact.writeCsv":
		output := requiredString(s, "outputPath")
		if err := ensureManagedPath(input, output); err != nil {
			return nil, err
		}
		table, err := tableResultForArtifact(input, s, state)
		if err != nil {
			return nil, err
		}
		if err := writeTableCSV(output, table); err != nil {
			return nil, err
		}
		state.lastOutput = output
		stage := stageLabelForStep(s)
		emitContext(&stage, "Remembered generated CSV: "+filepath.Base(output), 0.88, []string{output}, artifactContextItem(output, "CSV generated from recent records"))
		return []string{output}, verifyNonEmpty(output)
	case "artifact.writeJson":
		output := requiredString(s, "outputPath")
		if err := ensureManagedPath(input, output); err != nil {
			return nil, err
		}
		if state.lastTableResult != nil {
			if err := writeJSONFile(output, state.lastTableResult); err != nil {
				return nil, err
			}
		} else if state.lastQueryResult != nil {
			if err := writeJSONFile(output, state.lastQueryResult); err != nil {
				return nil, err
			}
		} else if state.lastInspection != nil {
			if err := writeJSONFile(output, state.lastInspection); err != nil {
				return nil, err
			}
		} else {
			return nil, errors.New("artifact.writeJson needs prior data, query, or inspection result")
		}
		state.lastOutput = output
		return []string{output}, verifyNonEmpty(output)
	case "artifact.writePdf":
		output := requiredString(s, "outputPath")
		if err := ensureManagedPath(input, output); err != nil {
			return nil, err
		}
		body := ""
		if state.lastTableResult != nil || looksLikeTableResultPath(optionalString(s, "inputPath", "")) {
			table, err := tableResultForArtifact(input, s, state)
			if err != nil {
				return nil, err
			}
			body = markdownFromTableResult(table)
		} else {
			result, err := queryResultForArtifact(input, s, state)
			if err != nil {
				return nil, err
			}
			body = formatPDFQueryResult(result)
		}
		if err := writeTextPDF(output, body); err != nil {
			return nil, err
		}
		state.lastOutput = output
		return []string{output}, verifyPDF(output)
	case "artifact.writeMarkdown":
		output := requiredString(s, "outputPath")
		if err := ensureManagedPath(input, output); err != nil {
			return nil, err
		}
		body := optionalString(s, "body", "")
		if state.lastTableResult != nil || looksLikeTableResultPath(optionalString(s, "inputPath", "")) {
			table, err := tableResultForArtifact(input, s, state)
			if err != nil {
				return nil, err
			}
			body = markdownFromTableResult(table)
		} else if state.lastQueryResult != nil || optionalString(s, "inputPath", "") != "" {
			result, err := queryResultForArtifact(input, s, state)
			if err != nil {
				return nil, err
			}
			body = markdownFromPDFQueryResult(result)
		} else if strings.TrimSpace(body) == "" {
			var err error
			body, err = synthesizeMarkdown(input.Prompt, optionalString(s, "query", input.Prompt), state.lastSearchResult)
			if err != nil {
				return nil, err
			}
		}
		if err := writeMarkdownFile(output, body); err != nil {
			return nil, err
		}
		state.lastOutput = output
		return []string{output}, verifyNonEmpty(output)
	case "artifact.writeZip":
		output := requiredString(s, "outputPath")
		if err := ensureManagedPath(input, output); err != nil {
			return nil, err
		}
		files, err := fileCandidatesForZip(input, s, state)
		if err != nil {
			return nil, err
		}
		if err := writeZipArchive(output, files); err != nil {
			return nil, err
		}
		state.lastOutput = output
		state.lastAnswer = fmt.Sprintf("Created zip archive: %s\nFiles: %d", output, len(files))
		return []string{output}, verifyNonEmpty(output)
	case "answer.respond":
		body := strings.TrimSpace(optionalString(s, "body", ""))
		if body == "" && state.lastQueryResult != nil {
			body = formatConcisePDFAnswer(state.lastQueryResult)
		}
		if body == "" && state.lastTableResult != nil {
			body = formatConciseTableAnswer(state.lastTableResult)
		}
		if body == "" {
			body = formatFileSelectionAnswer(input, state.selectedFiles)
		}
		if body == "" && state.lastFileListReady && len(state.selectedFiles) == 0 {
			body = "I did not find any readable files matching that request."
		}
		if body == "" && state.lastLocalFile != "" {
			body = formatLatestFileAnswer(state.lastLocalFile)
		}
		if body == "" {
			body = "Done."
		}
		state.lastAnswer = body
		stage := stageLabelForStep(s)
		emit("answer", &stage, body, 0.95, fileCandidatePaths(state.selectedFiles))
		return nil, nil
	case "contact.resolve":
		contact, err := resolveContact(optionalString(s, "name", optionalString(s, "to", optionalString(s, "recipient", input.Prompt))))
		if err != nil {
			return nil, err
		}
		state.lastContact = contact
		stage := stageLabelForStep(s)
		emit("log", &stage, "Resolved contact: "+contact.Name, 0.72, nil)
		emitContext(&stage, "Remembered recipient: "+contact.Name, 0.73, nil, newContextItem("recipient", contact.Name, contact.Email+" "+contact.Phone, "", "macOS Contacts", 0.9, []string{"email", "message"}))
		return nil, nil
	case "mail.composeDraft":
		draftID, err := composeMailDraft(input, s)
		if err == nil {
			state.draftID = draftID
		}
		return nil, err
	case "mail.sendDraft":
		stage := stageLabelForStep(s)
		if !input.AllowSend {
			state.waitingForConfirmation = true
			emit("confirmationRequired", &stage, "Email send is waiting for explicit user confirmation.", 1, nil)
			return nil, nil
		}
		if state.draftID == "" {
			return nil, errors.New("mail.sendDraft needs a draft created earlier in the plan")
		}
		return nil, sendMailDraft(state.draftID)
	case "message.composeDraft":
		stage := stageLabelForStep(s)
		draft, err := prepareMessageDraft(input, s, state)
		if err != nil {
			return nil, err
		}
		if !input.AllowSend {
			state.waitingForConfirmation = true
			emit("confirmationRequired", &stage, messageConfirmationSummary(draft), 1, draft.Attachments)
			return nil, nil
		}
		return nil, sendPreparedMessage(draft)
	case "message.sendDraft":
		stage := stageLabelForStep(s)
		draft, err := prepareMessageDraft(input, s, state)
		if err != nil {
			return nil, err
		}
		if !input.AllowSend {
			state.waitingForConfirmation = true
			emit("confirmationRequired", &stage, messageConfirmationSummary(draft), 1, draft.Attachments)
			return nil, nil
		}
		return nil, sendPreparedMessage(draft)
	default:
		return nil, fmt.Errorf("unsupported tool: %s", s.Tool)
	}
}

func responseSchema() map[string]any {
	stringOrNull := map[string]any{"anyOf": []map[string]string{{"type": "string"}, {"type": "null"}}}
	clarificationOrNull := map[string]any{
		"anyOf": []any{
			map[string]any{
				"type":                 "object",
				"additionalProperties": false,
				"required":             []string{"question", "options", "recommended_option_id", "freeform_allowed", "reason"},
				"properties": map[string]any{
					"question": map[string]any{"type": "string"},
					"options": map[string]any{
						"type": "array",
						"items": map[string]any{
							"type":                 "object",
							"additionalProperties": false,
							"required":             []string{"id", "label", "detail", "prompt"},
							"properties": map[string]any{
								"id":     map[string]any{"type": "string"},
								"label":  map[string]any{"type": "string"},
								"detail": stringOrNull,
								"prompt": stringOrNull,
							},
						},
					},
					"recommended_option_id": stringOrNull,
					"freeform_allowed":      map[string]any{"type": "boolean"},
					"reason":                map[string]any{"type": "string"},
				},
			},
			map[string]any{"type": "null"},
		},
	}
	return map[string]any{
		"type":                 "object",
		"additionalProperties": false,
		"required":             []string{"status", "confidence", "missing_slots", "ambiguities", "user_message", "suggested_prompt", "clarification", "steps", "verifier_expectations", "risk_notes"},
		"properties": map[string]any{
			"status":                map[string]any{"type": "string", "enum": []string{"ready", "needs_clarification", "blocked"}},
			"confidence":            map[string]any{"type": "number"},
			"missing_slots":         map[string]any{"type": "array", "items": map[string]any{"type": "string"}},
			"ambiguities":           map[string]any{"type": "array", "items": map[string]any{"type": "string"}},
			"user_message":          map[string]any{"type": "string"},
			"suggested_prompt":      stringOrNull,
			"clarification":         clarificationOrNull,
			"verifier_expectations": map[string]any{"type": "array", "items": map[string]any{"type": "string"}},
			"risk_notes":            map[string]any{"type": "array", "items": map[string]any{"type": "string"}},
			"steps": map[string]any{
				"type": "array",
				"items": map[string]any{
					"type":                 "object",
					"additionalProperties": false,
					"required":             []string{"id", "tool", "args"},
					"properties": map[string]any{
						"id":   map[string]any{"type": "string"},
						"tool": map[string]any{"type": "string", "enum": allowedTools()},
						"args": argumentObjectSchema(),
					},
				},
			},
		},
	}
}

func argumentObjectSchema() map[string]any {
	keys := []string{
		"url",
		"query",
		"reference",
		"itemID",
		"kind",
		"name",
		"recipient",
		"contactName",
		"channel",
		"handle",
		"instruction",
		"selector",
		"text",
		"direction",
		"amount",
		"extension",
		"mode",
		"recursive",
		"minBytes",
		"maxBytes",
		"nameContains",
		"sortBy",
		"descending",
		"count",
		"sourcePath",
		"outputPath",
		"expectedContentType",
		"folderPath",
		"path",
		"inputPath",
		"to",
		"subject",
		"body",
		"attachments",
		"inputPaths",
		"filter",
		"waitSeconds",
	}
	properties := map[string]any{}
	for _, key := range keys {
		properties[key] = argumentValueSchema()
	}
	return map[string]any{
		"type":                 "object",
		"additionalProperties": false,
		"required":             keys,
		"properties":           properties,
	}
}

func argumentValueSchema() map[string]any {
	return map[string]any{
		"anyOf": []map[string]any{
			{"type": "string"},
			{"type": "number"},
			{"type": "integer"},
			{"type": "boolean"},
			{"type": "array", "items": map[string]any{
				"anyOf": []map[string]string{
					{"type": "string"},
					{"type": "number"},
					{"type": "integer"},
					{"type": "boolean"},
				},
			}},
			{"type": "null"},
		},
	}
}

func responseOutputText(data []byte) (string, error) {
	var decoded struct {
		Output []struct {
			Content []struct {
				Type string `json:"type"`
				Text string `json:"text"`
			} `json:"content"`
		} `json:"output"`
	}
	if err := json.Unmarshal(data, &decoded); err != nil {
		return "", err
	}
	for _, item := range decoded.Output {
		for _, content := range item.Content {
			if content.Type == "output_text" && content.Text != "" {
				return content.Text, nil
			}
		}
	}
	return "", errors.New("planner response did not include output_text")
}

func normalizePlan(prompt string, p *plan) *plan {
	if p.Status == "" {
		if p.Confidence < confidenceThreshold || len(p.MissingSlots) > 0 {
			p.Status = "needs_clarification"
		} else {
			p.Status = "ready"
		}
	}
	if p.MissingSlots == nil {
		p.MissingSlots = []string{}
	}
	if p.Ambiguities == nil {
		p.Ambiguities = []string{}
	}
	if p.UserMessage == "" {
		p.UserMessage = "Task"
	}
	if p.Steps == nil {
		p.Steps = []step{}
	}
	if p.VerifierExpectations == nil {
		p.VerifierExpectations = []string{}
	}
	if p.RiskNotes == nil {
		p.RiskNotes = []string{}
	}
	if p.Clarification != nil {
		p.Clarification = normalizeClarification(p.Clarification)
	}
	return p
}

func normalizeClarification(c *clarification) *clarification {
	if c == nil {
		return nil
	}
	c.Question = strings.TrimSpace(c.Question)
	if c.Options == nil {
		c.Options = []clarificationOption{}
	}
	if len(c.Options) > 4 {
		c.Options = c.Options[:4]
	}
	seen := map[string]bool{}
	var options []clarificationOption
	for i, option := range c.Options {
		option.ID = strings.TrimSpace(option.ID)
		if option.ID == "" {
			option.ID = fmt.Sprintf("option_%d", i+1)
		}
		option.Label = strings.TrimSpace(option.Label)
		if option.Label == "" {
			option.Label = "Use option " + strconv.Itoa(i+1)
		}
		if seen[option.ID] {
			option.ID = fmt.Sprintf("%s_%d", option.ID, i+1)
		}
		seen[option.ID] = true
		options = append(options, option)
	}
	c.Options = options
	if c.RecommendedOptionID != nil {
		recommended := strings.TrimSpace(*c.RecommendedOptionID)
		c.RecommendedOptionID = strPtr(recommended)
	}
	c.Reason = strings.TrimSpace(c.Reason)
	return c
}

func canonicalizePlan(input commandInput, p *plan) *plan {
	if p == nil {
		return nil
	}
	p = maybeSynthesizeLatestFileToCSVPlan(input, p)
	p = maybeSynthesizeLatestFileAnswerPlan(input, p)
	p = maybeSynthesizeLatestFileOpenPlan(input, p)
	p = maybeRepairLatestFileOpenPlan(input, p)
	p = maybeClarifyAmbiguousHighestVendor(input, p)
	p = maybeSynthesizeRecentContextDocumentPlan(input, p)
	p = maybeSynthesizeRecentRecordsCSVPlan(input, p)
	p = maybeSynthesizeRecentContextCSVPlan(input, p)
	p = maybeSynthesizeRecentArtifactRevealPlan(input, p)
	p = maybeSynthesizeFileRankingPlan(input, p)
	p = maybeSynthesizeLocalPDFQueryPlan(input, p)
	memory := planMemory{}
	var issues []string
	needsMailConfirmation := false
	needsMessageConfirmation := false

	for i := range p.Steps {
		stepIssues := canonicalizeStep(input, &p.Steps[i], &memory)
		if p.Steps[i].Tool == "mail.sendDraft" {
			needsMailConfirmation = true
		}
		if p.Steps[i].Tool == "message.composeDraft" || p.Steps[i].Tool == "message.sendDraft" {
			needsMessageConfirmation = true
		}
		issues = append(issues, stepIssues...)
		rememberStepArtifacts(p.Steps[i], &memory)
	}
	repairLocalImportUserMessage(input, p)

	if needsMailConfirmation && !containsString(p.RiskNotes, "mail.sendDraft requires explicit confirmation before sending.") {
		p.RiskNotes = append(p.RiskNotes, "mail.sendDraft requires explicit confirmation before sending.")
	}
	if needsMessageConfirmation && !containsString(p.RiskNotes, "message.sendDraft requires explicit confirmation before sending.") {
		p.RiskNotes = append(p.RiskNotes, "message.sendDraft requires explicit confirmation before sending.")
	}

	if len(issues) > 0 && p.Status == "ready" {
		p.Status = "needs_clarification"
		p.MissingSlots = uniqueStrings(append(p.MissingSlots, issues...))
		if p.UserMessage == "" || p.UserMessage == "Generic LLM Tool Planner Runtime" || p.UserMessage == "Task" {
			p.UserMessage = "I need a little more information before I can run this safely: " + strings.Join(issues, ", ")
		}
	}

	if p.MissingSlots == nil {
		p.MissingSlots = []string{}
	}
	p.MissingSlots = uniqueStrings(p.MissingSlots)
	if isRiskOverride(input.RiskOverride) && p.Status == "needs_clarification" && len(p.MissingSlots) == 0 && len(p.Steps) > 0 {
		p.Status = "ready"
		if p.Confidence < confidenceThreshold {
			p.Confidence = confidenceThreshold
		}
		note := "User selected Run Anyway with " + input.RiskOverride + " risk tolerance."
		if !containsString(p.RiskNotes, note) {
			p.RiskNotes = append(p.RiskNotes, note)
		}
	}
	ensureClarification(input, p)
	return p
}

func ensureClarification(input commandInput, p *plan) {
	if p == nil || p.Status != "needs_clarification" {
		return
	}
	if p.Clarification != nil && len(p.Clarification.Options) > 0 {
		p.Clarification = normalizeClarification(p.Clarification)
		return
	}

	question := strings.TrimSpace(p.UserMessage)
	if question == "" || question == "Generic LLM Tool Planner Runtime" || question == "Task" {
		question = "I need one more detail before I can run this safely."
	}

	var options []clarificationOption
	var recommended *string
	if hasAmbiguousContextReference(p) {
		options, recommended = contextReferenceClarificationOptions(input)
	}
	if p.SuggestedPrompt != nil {
		suggested := strings.TrimSpace(*p.SuggestedPrompt)
		if suggested != "" {
			id := "use-suggested-prompt"
			recommended = &id
			options = append(options, clarificationOption{
				ID:     id,
				Label:  "Use suggested prompt",
				Detail: strPtr(suggested),
				Prompt: strPtr(suggested),
			})
		}
	}
	if folder := inferAllowedFolderPath(input); folder != "" {
		options = append(options, clarificationOption{
			ID:     "show-folder",
			Label:  "Show folder",
			Detail: strPtr(folder),
			Prompt: strPtr(fmt.Sprintf("show the folder at %q", folder)),
		})
	}
	if len(options) == 0 {
		p.Clarification = &clarification{
			Question:        question,
			Options:         []clarificationOption{},
			FreeformAllowed: true,
			Reason:          firstNonEmptyFromSlices(p.Ambiguities, p.MissingSlots),
		}
		return
	}
	p.Clarification = normalizeClarification(&clarification{
		Question:            question,
		Options:             options,
		RecommendedOptionID: recommended,
		FreeformAllowed:     true,
		Reason:              firstNonEmptyFromSlices(p.Ambiguities, p.MissingSlots),
	})
}

func contextReferenceClarificationOptions(input commandInput) ([]clarificationOption, *string) {
	var options []clarificationOption
	var recommended *string
	for _, item := range input.RecentContext {
		if len(options) >= 3 {
			break
		}
		if item.Path == nil || *item.Path == "" {
			continue
		}
		id := "use-context-" + strconv.Itoa(len(options)+1)
		if item.IsActive || (input.ActiveContextID != "" && item.ID == input.ActiveContextID) {
			recommended = &id
		}
		prompt := strings.TrimSpace(input.Prompt) + fmt.Sprintf(" using %q", *item.Path)
		options = append(options, clarificationOption{
			ID:     id,
			Label:  "Use " + item.Label,
			Detail: strPtr(*item.Path),
			Prompt: strPtr(prompt),
		})
	}
	options = append(options, clarificationOption{
		ID:     "choose-another-file",
		Label:  "Choose another file",
		Detail: strPtr("Pick a different local file."),
		Prompt: strPtr(strings.TrimSpace(input.Prompt)),
	})
	return options, recommended
}

func maybeSynthesizeLatestFileAnswerPlan(input commandInput, p *plan) *plan {
	if p == nil || len(p.Steps) > 0 || !isLatestFileAnswerPrompt(input.Prompt) {
		return p
	}
	folder := inferAllowedFolderPath(input)
	if folder == "" {
		return p
	}
	extension := extensionHintFromText(input.Prompt)
	p.Status = "ready"
	if p.Confidence < 0.74 {
		p.Confidence = 0.74
	}
	p.MissingSlots = []string{}
	p.Ambiguities = []string{}
	p.UserMessage = "I’ll find the latest matching file in " + folder + " and answer here without opening it."
	p.Steps = []step{
		{ID: "find_latest_file", Tool: "file.findLatest", Args: map[string]any{"folderPath": folder, "extension": extension}},
		{ID: "answer_latest_file", Tool: "answer.respond", Args: map[string]any{}},
	}
	p.VerifierExpectations = []string{
		"The latest readable regular file is selected from the requested folder.",
		"The answer is returned inline without opening or revealing the file.",
	}
	return p
}

func isLatestFileAnswerPrompt(prompt string) bool {
	lower := strings.ToLower(prompt)
	hasLatest := strings.Contains(lower, "latest") ||
		strings.Contains(lower, "newest") ||
		strings.Contains(lower, "most recent")
	hasFolder := strings.Contains(lower, "download") ||
		strings.Contains(lower, "desktop") ||
		strings.Contains(lower, "documents")
	asksQuestion := strings.Contains(lower, "what") ||
		strings.Contains(lower, "which") ||
		strings.Contains(lower, "tell me") ||
		strings.Contains(lower, "find")
	explicitAction := strings.Contains(lower, "open") ||
		strings.Contains(lower, "show") ||
		strings.Contains(lower, "reveal") ||
		strings.Contains(lower, "save") ||
		strings.Contains(lower, "convert") ||
		strings.Contains(lower, "send") ||
		strings.Contains(lower, "email") ||
		strings.Contains(lower, "message")
	return hasLatest && hasFolder && asksQuestion && !explicitAction
}

func maybeSynthesizeLatestFileOpenPlan(input commandInput, p *plan) *plan {
	if p == nil || len(p.Steps) > 0 || !isLatestFileOpenPrompt(input.Prompt) {
		return p
	}
	folder := inferAllowedFolderPath(input)
	if folder == "" {
		return p
	}
	return setLatestFileOpenPlan(input, p, folder)
}

func maybeRepairLatestFileOpenPlan(input commandInput, p *plan) *plan {
	if p == nil || len(p.Steps) == 0 || !isLatestFileOpenPrompt(input.Prompt) {
		return p
	}
	for _, s := range p.Steps {
		if s.Tool == "file.findLatest" {
			return p
		}
	}
	for _, s := range p.Steps {
		if s.Tool != "file.open" {
			continue
		}
		target := optionalString(s, "inputPath", "")
		if target == "" {
			target = optionalString(s, "path", "")
		}
		if target == "" {
			target = optionalString(s, "url", "")
		}
		if folder := latestOpenFolderTarget(input, target); folder != "" {
			return setLatestFileOpenPlan(input, p, folder)
		}
	}
	return p
}

func latestOpenFolderTarget(input commandInput, target string) string {
	if target != "" {
		targetAbs, err := filepath.Abs(expandHome(target))
		if err == nil {
			if info, statErr := os.Stat(targetAbs); statErr == nil && info.IsDir() {
				if err := ensureAllowedReadPath(input, targetAbs); err == nil {
					return targetAbs
				}
			}
		}
	}
	lowerTarget := strings.ToLower(target)
	if target == "" || strings.Contains(lowerTarget, "download") || strings.Contains(lowerTarget, "desktop") || strings.Contains(lowerTarget, "document") {
		return inferAllowedFolderPath(input)
	}
	return ""
}

func setLatestFileOpenPlan(input commandInput, p *plan, folder string) *plan {
	p.Status = "ready"
	if p.Confidence < 0.75 {
		p.Confidence = 0.75
	}
	p.MissingSlots = []string{}
	p.UserMessage = "I’ll find the latest file in " + folder + " and open that file."
	p.Steps = []step{
		{
			ID:   "find_latest_file",
			Tool: "file.findLatest",
			Args: map[string]any{"folderPath": folder},
		},
		{
			ID:   "open_latest_file",
			Tool: "file.open",
			Args: map[string]any{"inputPath": "latest file from previous step"},
		},
	}
	if len(p.VerifierExpectations) == 0 {
		p.VerifierExpectations = []string{"The latest readable regular file is selected from the requested folder.", "macOS open is invoked on the selected file, not the containing folder."}
	}
	return p
}

func isLatestFileOpenPrompt(prompt string) bool {
	lower := strings.ToLower(prompt)
	hasLatest := strings.Contains(lower, "latest") ||
		strings.Contains(lower, "newest") ||
		strings.Contains(lower, "most recent")
	hasFile := strings.Contains(lower, "file") || strings.Contains(lower, "document")
	hasFolderHint := strings.Contains(lower, "download") ||
		strings.Contains(lower, "desktop") ||
		strings.Contains(lower, "documents")
	hasOpen := strings.Contains(lower, "open") || strings.Contains(lower, "show") || strings.Contains(lower, "reveal")
	return hasLatest && hasOpen && (hasFile || hasFolderHint)
}

func maybeSynthesizeFileRankingPlan(input commandInput, p *plan) *plan {
	if p == nil || !needsFileRankingPlan(input, p) {
		return p
	}
	folder := inferAllowedFolderPath(input)
	if folder == "" {
		if p.Status == "ready" {
			p.Status = "needs_clarification"
		}
		p.MissingSlots = uniqueStrings(append(p.MissingSlots, "file.list.folderPath"))
		p.UserMessage = "Which folder should I inspect for the largest files?"
		return p
	}

	count := rankingCountFromPrompt(input.Prompt)
	if count < 1 {
		count = 1
	}
	p.Status = "ready"
	if p.Confidence < 0.75 {
		p.Confidence = 0.75
	}
	p.MissingSlots = []string{}
	p.UserMessage = fileRankingUserMessage(input.Prompt, folder, count)
	p.Steps = []step{
		{ID: "list_files", Tool: "file.list", Args: map[string]any{"folderPath": folder, "recursive": true}},
		{ID: "sort_files_by_size", Tool: "file.sort", Args: map[string]any{"sortBy": "size", "descending": true}},
		{ID: "select_files", Tool: "file.select", Args: map[string]any{"count": count}},
	}
	if isZipFileRankingPrompt(input.Prompt) {
		zipPath := defaultOutputPath(input, fmt.Sprintf("largest_%d_files.zip", count))
		p.Steps = append(p.Steps,
			step{ID: "write_zip", Tool: "artifact.writeZip", Args: map[string]any{"outputPath": zipPath}},
			step{ID: "verify_zip_exists", Tool: "file.verifyExists", Args: map[string]any{"path": zipPath}},
			step{ID: "verify_zip_non_empty", Tool: "file.verifyNonEmpty", Args: map[string]any{"path": zipPath}},
		)
	} else {
		p.Steps = append(p.Steps, step{ID: "answer_with_selected_files", Tool: "answer.respond", Args: map[string]any{}})
	}
	p.VerifierExpectations = []string{
		"Readable regular files are listed from the requested folder.",
		"Files are sorted by byte size descending.",
		"The selected file set is returned to the user or archived under outputRoot.",
	}
	return p
}

func needsFileRankingPlan(input commandInput, p *plan) bool {
	if isFileRankingPrompt(input.Prompt) {
		return true
	}
	if p == nil {
		return false
	}
	for _, s := range p.Steps {
		if s.Tool != "file.search" {
			continue
		}
		if isFileRankingPrompt(optionalString(s, "query", "")) {
			return true
		}
	}
	return false
}

func isFileRankingPrompt(prompt string) bool {
	lower := strings.ToLower(prompt)
	hasFile := strings.Contains(lower, "file") || strings.Contains(lower, "files") || strings.Contains(lower, "folder") || strings.Contains(lower, "desktop") || strings.Contains(lower, "download") || strings.Contains(lower, "documents")
	hasRanking := strings.Contains(lower, "largest") ||
		strings.Contains(lower, "biggest") ||
		strings.Contains(lower, "heaviest") ||
		strings.Contains(lower, "top ") ||
		strings.Contains(lower, "by size")
	return hasFile && hasRanking
}

func isZipFileRankingPrompt(prompt string) bool {
	lower := strings.ToLower(prompt)
	return strings.Contains(lower, "zip") || strings.Contains(lower, "archive") || strings.Contains(lower, "compress")
}

func rankingCountFromPrompt(prompt string) int {
	lower := strings.ToLower(prompt)
	patterns := []*regexp.Regexp{
		regexp.MustCompile(`\btop\s+(\d+)`),
		regexp.MustCompile(`\b(\d+)\s+(?:largest|biggest|heaviest)`),
		regexp.MustCompile(`(?:largest|biggest|heaviest)\s+(\d+)`),
	}
	for _, pattern := range patterns {
		match := pattern.FindStringSubmatch(lower)
		if len(match) == 2 {
			if count, err := strconv.Atoi(match[1]); err == nil && count > 0 {
				return count
			}
		}
	}
	return 1
}

func fileRankingUserMessage(prompt, folder string, count int) string {
	if isZipFileRankingPrompt(prompt) {
		return fmt.Sprintf("I’ll list files in %s, sort them by size, select the top %d, and create a zip archive.", folder, count)
	}
	if count == 1 {
		return "I’ll list files in " + folder + ", sort them by size, and answer with the largest file."
	}
	return fmt.Sprintf("I’ll list files in %s, sort them by size, and answer with the top %d largest files.", folder, count)
}

func maybeSynthesizeLatestFileToCSVPlan(input commandInput, p *plan) *plan {
	if p == nil || !isLatestFileToCSVPrompt(input.Prompt) {
		return p
	}
	folder := inferAllowedFolderPath(input)
	if folder == "" {
		return p
	}
	if p.Status == "ready" && hasGenericTableCSVFlow(p.Steps) {
		return p
	}
	p.Status = "ready"
	if p.Confidence < 0.72 {
		p.Confidence = 0.72
	}
	p.MissingSlots = []string{}
	p.Ambiguities = removeGenericCSVAmbiguities(p.Ambiguities)
	p.UserMessage = "I’ll find the latest file in " + folder + ", inspect it, infer a structured table from its contents, and write a CSV."
	p.Steps = []step{
		{ID: "find_latest_file", Tool: "file.findLatest", Args: map[string]any{"folderPath": folder}},
		{ID: "inspect_latest_file", Tool: "file.inspect", Args: map[string]any{"inputPath": "latest file from previous step"}},
		{ID: "extract_latest_text", Tool: "document.extractText", Args: map[string]any{"inputPath": "latest file from previous step", "outputPath": defaultOutputPath(input, "latest_download_extracted_text.json")}},
		{ID: "infer_structured_table", Tool: "data.inferTable", Args: map[string]any{"inputPath": defaultOutputPath(input, "latest_download_extracted_text.json"), "instruction": input.Prompt, "outputPath": defaultOutputPath(input, "latest_download_inferred_table.json")}},
		{ID: "write_structured_csv", Tool: "artifact.writeCsv", Args: map[string]any{"outputPath": defaultOutputPath(input, "latest_download_structured.csv")}},
		{ID: "verify_csv_exists", Tool: "file.verifyExists", Args: map[string]any{"path": defaultOutputPath(input, "latest_download_structured.csv")}},
		{ID: "verify_csv_non_empty", Tool: "file.verifyNonEmpty", Args: map[string]any{"path": defaultOutputPath(input, "latest_download_structured.csv")}},
	}
	p.VerifierExpectations = []string{
		"The latest readable regular file is selected from the requested folder.",
		"The selected file is inspected before extraction.",
		"Readable content is converted into structured rows before CSV export.",
		"The CSV artifact is written under outputRoot and verified non-empty.",
	}
	return p
}

func isLatestFileToCSVPrompt(prompt string) bool {
	lower := strings.ToLower(prompt)
	hasLatest := strings.Contains(lower, "latest") || strings.Contains(lower, "newest") || strings.Contains(lower, "most recent")
	hasFolder := strings.Contains(lower, "download") || strings.Contains(lower, "desktop") || strings.Contains(lower, "documents")
	hasCSV := strings.Contains(lower, "csv")
	hasTransform := strings.Contains(lower, "convert") || strings.Contains(lower, "structured") || strings.Contains(lower, "infer") || strings.Contains(lower, "extract")
	return hasLatest && hasFolder && hasCSV && hasTransform
}

func hasGenericTableCSVFlow(steps []step) bool {
	seenFind := false
	seenInspect := false
	seenExtract := false
	seenInfer := false
	seenWrite := false
	for _, s := range steps {
		switch s.Tool {
		case "file.findLatest", "file.search":
			seenFind = true
		case "file.inspect":
			seenInspect = true
		case "document.extractText", "file.readText":
			seenExtract = true
		case "data.inferTable":
			seenInfer = true
		case "artifact.writeCsv":
			seenWrite = true
		}
	}
	return seenFind && seenInspect && seenExtract && seenInfer && seenWrite
}

func removeGenericCSVAmbiguities(values []string) []string {
	var kept []string
	for _, value := range values {
		lower := strings.ToLower(value)
		if strings.Contains(lower, "csv structure") || strings.Contains(lower, "extraction approach") {
			continue
		}
		kept = append(kept, value)
	}
	return kept
}

func maybeClarifyAmbiguousHighestVendor(input commandInput, p *plan) *plan {
	if p == nil || len(p.Steps) > 0 || !isHighestVendorPrompt(input.Prompt) || highestVendorMetric(input.Prompt) != "" {
		return p
	}
	if recentContextPath(input, "file") == "" && recentContextPath(input, "extractedText") == "" {
		return p
	}
	p.Status = "needs_clarification"
	p.Confidence = maxFloat(p.Confidence, 0.70)
	p.MissingSlots = uniqueStrings(append(p.MissingSlots, "highest_vendor_metric"))
	p.UserMessage = "Highest by what?"
	p.Clarification = &clarification{
		Question: "Highest vendor by which metric?",
		Options: []clarificationOption{
			{ID: "count", Label: "Count transactions", Detail: strPtr("Group by vendor and choose the most transactions."), Prompt: strPtr("get the highest vendor by transaction count")},
			{ID: "total_amount", Label: "Total amount", Detail: strPtr("Group by vendor and choose the largest total amount."), Prompt: strPtr("get the highest vendor by total amount")},
			{ID: "single_largest", Label: "Single largest", Detail: strPtr("Find the vendor on the single largest transaction."), Prompt: strPtr("get the vendor with the single largest transaction")},
		},
		RecommendedOptionID: strPtr("count"),
		FreeformAllowed:     true,
		Reason:              "Highest can mean count, total amount, or single largest transaction.",
	}
	return p
}

func maybeSynthesizeRecentContextDocumentPlan(input commandInput, p *plan) *plan {
	if p == nil || !isRecentDocumentFollowupPrompt(input.Prompt) {
		return p
	}
	if isSaveRowsCSVPrompt(input.Prompt) {
		return p
	}
	if isHighestVendorPrompt(input.Prompt) && highestVendorMetric(input.Prompt) == "" {
		return p
	}
	source := recentContextPath(input, "extractedText")
	activeFile := recentContextPath(input, "file")
	if source == "" && activeFile == "" {
		return p
	}
	if len(p.Steps) > 0 {
		if p.Status == "needs_clarification" && activeFile != "" && hasAmbiguousContextReference(p) {
			p.Status = "ready"
			p.Confidence = maxFloat(p.Confidence, 0.74)
			p.MissingSlots = removeContextReferenceAmbiguities(p.MissingSlots)
			p.Ambiguities = removeContextReferenceAmbiguities(p.Ambiguities)
			p.Clarification = nil
			if p.UserMessage == "" || strings.Contains(strings.ToLower(p.UserMessage), "choose") {
				p.UserMessage = "I’ll use the active file from recent context and answer the follow-up."
			}
		}
		return p
	}
	extractOutput := defaultOutputPath(input, "active_file_extracted_text.json")
	resultOutput := defaultOutputPath(input, "active_file_answer.json")
	p.Status = "ready"
	p.Confidence = maxFloat(p.Confidence, 0.76)
	p.MissingSlots = []string{}
	p.Ambiguities = removeHighestMetricAmbiguities(p.Ambiguities)
	if isDocumentIdentityPrompt(input.Prompt) {
		p.UserMessage = "I’ll use the active file from recent context, read it, and summarize what it is."
		p.Steps = []step{
			{ID: "resolve_active_file", Tool: "context.resolveReference", Args: map[string]any{"reference": "this file", "kind": "file"}},
			{ID: "extract_active_text", Tool: "document.extractText", Args: map[string]any{"inputPath": "this file", "outputPath": extractOutput}},
			{ID: "summarize_active_file", Tool: "document.summarize", Args: map[string]any{"inputPath": extractOutput, "query": "Identify what this document is and summarize the key contents with concise source evidence."}},
			{ID: "show_answer", Tool: "answer.respond", Args: map[string]any{}},
		}
	} else {
		metric := highestVendorMetric(input.Prompt)
		query := input.Prompt
		if metric != "" && isHighestVendorPrompt(input.Prompt) {
			query = "Find the highest vendor by " + metric + ". Return the vendor, metric value, concise evidence, and do not merge similarly named vendors."
		}
		p.UserMessage = "I’ll use the active file from recent context, read it, and answer the follow-up with evidence."
		p.Steps = []step{
			{ID: "resolve_active_file", Tool: "context.resolveReference", Args: map[string]any{"reference": "this file", "kind": "file"}},
			{ID: "extract_active_text", Tool: "document.extractText", Args: map[string]any{"inputPath": "this file", "outputPath": extractOutput}},
			{ID: "query_active_file", Tool: "document.queryPdfText", Args: map[string]any{"inputPath": extractOutput, "query": query, "outputPath": resultOutput}},
			{ID: "show_answer", Tool: "answer.respond", Args: map[string]any{}},
		}
	}
	p.VerifierExpectations = []string{
		"The active file is resolved from recent context instead of asking for a path.",
		"Readable text is extracted before answering.",
		"The answer is based only on extracted evidence.",
	}
	return p
}

func hasAmbiguousContextReference(p *plan) bool {
	for _, value := range append(append([]string{}, p.MissingSlots...), p.Ambiguities...) {
		if strings.Contains(strings.ToLower(value), "ambiguous context reference") {
			return true
		}
	}
	if p.Clarification != nil && strings.Contains(strings.ToLower(p.Clarification.Reason+" "+p.Clarification.Question), "ambiguous context") {
		return true
	}
	return false
}

func removeContextReferenceAmbiguities(values []string) []string {
	var kept []string
	for _, value := range values {
		if strings.Contains(strings.ToLower(value), "ambiguous context reference") {
			continue
		}
		kept = append(kept, value)
	}
	return kept
}

func maybeSynthesizeRecentContextCSVPlan(input commandInput, p *plan) *plan {
	if p == nil || len(p.Steps) > 0 || !isSaveRowsCSVPrompt(input.Prompt) {
		return p
	}
	if p.Status == "needs_clarification" && p.Clarification != nil {
		return p
	}
	if source := recentContextPath(input, "records"); source != "" {
		return setRecentStructuredCSVPlan(input, p, "records", source, "important_rows.csv")
	}
	if source := recentContextPath(input, "queryResult"); source != "" {
		return setRecentStructuredCSVPlan(input, p, "queryResult", source, "important_rows.csv")
	}

	activeFile := recentContextPath(input, "file")
	extractedText := recentContextPath(input, "extractedText")
	if activeFile == "" && extractedText == "" {
		return p
	}

	tableOutput := defaultOutputPath(input, "important_rows_table.json")
	csvOutput := defaultOutputPath(input, "important_rows.csv")
	p.Status = "ready"
	p.Confidence = maxFloat(p.Confidence, 0.78)
	p.MissingSlots = []string{}
	p.Ambiguities = removeContextReferenceAmbiguities(p.Ambiguities)
	p.UserMessage = "I’ll use the active file from recent context, extract the important rows, save them as CSV, and verify the output."
	if extractedText != "" {
		p.Steps = []step{
			{ID: "infer_important_rows", Tool: "data.inferTable", Args: map[string]any{"inputPath": extractedText, "instruction": input.Prompt, "outputPath": tableOutput}},
			{ID: "write_important_rows_csv", Tool: "artifact.writeCsv", Args: map[string]any{"outputPath": csvOutput}},
			{ID: "verify_csv_exists", Tool: "file.verifyExists", Args: map[string]any{"path": csvOutput}},
			{ID: "verify_csv_non_empty", Tool: "file.verifyNonEmpty", Args: map[string]any{"path": csvOutput}},
		}
	} else {
		textOutput := defaultOutputPath(input, "active_file_extracted_text.json")
		p.Steps = []step{
			{ID: "resolve_active_file", Tool: "context.resolveReference", Args: map[string]any{"reference": "this file", "kind": "file"}},
			{ID: "extract_active_text", Tool: "document.extractText", Args: map[string]any{"inputPath": activeFile, "outputPath": textOutput}},
			{ID: "infer_important_rows", Tool: "data.inferTable", Args: map[string]any{"inputPath": textOutput, "instruction": input.Prompt, "outputPath": tableOutput}},
			{ID: "write_important_rows_csv", Tool: "artifact.writeCsv", Args: map[string]any{"outputPath": csvOutput}},
			{ID: "verify_csv_exists", Tool: "file.verifyExists", Args: map[string]any{"path": csvOutput}},
			{ID: "verify_csv_non_empty", Tool: "file.verifyNonEmpty", Args: map[string]any{"path": csvOutput}},
		}
	}
	p.VerifierExpectations = []string{
		"The active file or extracted text is resolved from recent context.",
		"Rows are inferred before CSV export.",
		"The CSV is written under outputRoot and verified non-empty.",
	}
	return p
}

func setRecentStructuredCSVPlan(input commandInput, p *plan, referenceKind, source, filename string) *plan {
	output := defaultOutputPath(input, filename)
	p.Status = "ready"
	p.Confidence = maxFloat(p.Confidence, 0.78)
	p.MissingSlots = []string{}
	p.Ambiguities = removeContextReferenceAmbiguities(p.Ambiguities)
	p.UserMessage = "I’ll use the latest structured result from recent context and save it as CSV."
	p.Steps = []step{
		{ID: "resolve_recent_records", Tool: "context.resolveReference", Args: map[string]any{"reference": "those rows", "kind": referenceKind}},
		{ID: "write_recent_csv", Tool: "artifact.writeCsv", Args: map[string]any{"inputPath": source, "outputPath": output}},
		{ID: "verify_csv", Tool: "file.verifyNonEmpty", Args: map[string]any{"path": output}},
	}
	p.VerifierExpectations = []string{
		"The records/query result are resolved from recent context.",
		"The CSV is written under outputRoot and verified non-empty.",
	}
	return p
}

func maybeSynthesizeRecentArtifactRevealPlan(input commandInput, p *plan) *plan {
	if p == nil || len(p.Steps) > 0 || !isRevealRecentArtifactPrompt(input.Prompt) {
		return p
	}
	artifact := recentContextPath(input, "artifact")
	if artifact == "" {
		return p
	}
	p.Status = "ready"
	p.Confidence = maxFloat(p.Confidence, 0.82)
	p.MissingSlots = []string{}
	p.Ambiguities = removeContextReferenceAmbiguities(p.Ambiguities)
	p.UserMessage = "I’ll reveal the saved artifact from recent context and show the verified path."
	p.Steps = []step{
		{ID: "resolve_saved_artifact", Tool: "context.resolveReference", Args: map[string]any{"reference": "it", "kind": "artifact"}},
		{ID: "reveal_saved_artifact", Tool: "file.open", Args: map[string]any{"inputPath": artifact}},
		{ID: "answer_saved_location", Tool: "answer.respond", Args: map[string]any{"body": "Saved artifact: " + artifact}},
	}
	p.VerifierExpectations = []string{
		"The saved artifact is resolved from recent context.",
		"macOS open is invoked on the artifact path.",
		"The final answer includes the exact saved path.",
	}
	return p
}

func maybeSynthesizeRecentRecordsCSVPlan(input commandInput, p *plan) *plan {
	if p == nil || len(p.Steps) > 0 || !isSaveThoseRecordsCSVPrompt(input.Prompt) {
		return p
	}
	if p.Status == "needs_clarification" && p.Clarification != nil {
		return p
	}
	source := recentContextPath(input, "records")
	referenceKind := "records"
	if source == "" {
		source = recentContextPath(input, "queryResult")
		referenceKind = "queryResult"
	}
	if source == "" {
		return p
	}
	return setRecentStructuredCSVPlan(input, p, referenceKind, source, "recent_result.csv")
}

func isRecentDocumentFollowupPrompt(prompt string) bool {
	lower := strings.ToLower(prompt)
	return isDocumentIdentityPrompt(prompt) ||
		isHighestVendorPrompt(prompt) ||
		strings.Contains(lower, "this file") ||
		strings.Contains(lower, "that file") ||
		strings.Contains(lower, "active file")
}

func isDocumentIdentityPrompt(prompt string) bool {
	lower := strings.ToLower(prompt)
	return strings.Contains(lower, "what is this file") ||
		strings.Contains(lower, "what's this file") ||
		strings.Contains(lower, "what is in this file") ||
		strings.Contains(lower, "summarize this file")
}

func isHighestVendorPrompt(prompt string) bool {
	lower := strings.ToLower(prompt)
	return strings.Contains(lower, "highest") && strings.Contains(lower, "vendor")
}

func highestVendorMetric(prompt string) string {
	lower := strings.ToLower(prompt)
	if strings.Contains(lower, "count") || strings.Contains(lower, "number of transaction") || strings.Contains(lower, "most transaction") {
		return "transaction count"
	}
	if strings.Contains(lower, "total") || strings.Contains(lower, "sum") || strings.Contains(lower, "amount") {
		return "total amount"
	}
	if strings.Contains(lower, "single largest") || strings.Contains(lower, "largest transaction") || strings.Contains(lower, "biggest transaction") {
		return "single largest transaction"
	}
	return ""
}

func isSaveThoseRecordsCSVPrompt(prompt string) bool {
	lower := strings.ToLower(prompt)
	hasReference := strings.Contains(lower, "those") || strings.Contains(lower, "that result") || strings.Contains(lower, "the result") || strings.Contains(lower, "transactions")
	return hasReference && strings.Contains(lower, "csv") && (strings.Contains(lower, "save") || strings.Contains(lower, "export") || strings.Contains(lower, "write"))
}

func isSaveRowsCSVPrompt(prompt string) bool {
	lower := strings.ToLower(prompt)
	hasCSV := strings.Contains(lower, "csv")
	hasWrite := strings.Contains(lower, "save") || strings.Contains(lower, "export") || strings.Contains(lower, "write")
	hasRows := strings.Contains(lower, "row") ||
		strings.Contains(lower, "record") ||
		strings.Contains(lower, "table") ||
		strings.Contains(lower, "transaction") ||
		strings.Contains(lower, "important")
	return hasCSV && hasWrite && hasRows
}

func isRevealRecentArtifactPrompt(prompt string) bool {
	lower := strings.ToLower(prompt)
	hasReveal := strings.Contains(lower, "show") ||
		strings.Contains(lower, "reveal") ||
		strings.Contains(lower, "open") ||
		strings.Contains(lower, "where")
	hasSaved := strings.Contains(lower, "saved") ||
		strings.Contains(lower, "save") ||
		strings.Contains(lower, "output") ||
		strings.Contains(lower, "artifact") ||
		strings.Contains(lower, "csv")
	hasReference := strings.Contains(lower, "it") ||
		strings.Contains(lower, "that") ||
		strings.Contains(lower, "the file") ||
		strings.Contains(lower, "where")
	return hasReveal && hasSaved && hasReference
}

func recentContextPath(input commandInput, kind string) string {
	kind = strings.ToLower(kind)
	if item := activeContextItem(input, kind); item != nil {
		if item.Path != nil && *item.Path != "" {
			return *item.Path
		}
		if strings.HasPrefix(item.Value, "/") || strings.HasPrefix(item.Value, "~") {
			return item.Value
		}
	}
	for _, item := range input.RecentContext {
		if strings.ToLower(item.Kind) != kind {
			continue
		}
		if item.Path != nil && *item.Path != "" {
			return *item.Path
		}
		if strings.HasPrefix(item.Value, "/") || strings.HasPrefix(item.Value, "~") {
			return item.Value
		}
	}
	return ""
}

func removeHighestMetricAmbiguities(values []string) []string {
	var kept []string
	for _, value := range values {
		lower := strings.ToLower(value)
		if strings.Contains(lower, "highest") && (strings.Contains(lower, "count") || strings.Contains(lower, "amount") || strings.Contains(lower, "single")) {
			continue
		}
		kept = append(kept, value)
	}
	return kept
}

func maxFloat(a, b float64) float64 {
	if a > b {
		return a
	}
	return b
}

func maybeSynthesizeLocalPDFQueryPlan(input commandInput, p *plan) *plan {
	if p == nil || len(p.Steps) > 0 || !isLocalPDFQueryPrompt(input.Prompt) {
		return p
	}
	source, err := resolveNamedPDFInAllowedRoots(input, "")
	if err != nil {
		if isAmbiguousLocalFileError(err) {
			p.MissingSlots = uniqueStrings(append(p.MissingSlots, err.Error()))
			p.Status = "needs_clarification"
		}
		return p
	}
	p.Status = "ready"
	if p.Confidence < 0.60 {
		p.Confidence = 0.60
	}
	p.MissingSlots = []string{}
	p.UserMessage = "I’ll check " + source + " and answer the PDF query."
	if len(p.Ambiguities) == 0 {
		p.Ambiguities = []string{"The local filename was inferred by searching allowed input folders for the named PDF."}
	}
	p.Steps = []step{
		{
			ID:   "import_local_pdf",
			Tool: "file.importLocal",
			Args: map[string]any{"sourcePath": source},
		},
		{
			ID:   "verify_pdf",
			Tool: "document.verifyPdf",
			Args: map[string]any{},
		},
		{
			ID:   "extract_pdf_text",
			Tool: "document.extractPdfText",
			Args: map[string]any{},
		},
		{
			ID:   "query_pdf_text",
			Tool: "document.queryPdfText",
			Args: map[string]any{"query": input.Prompt},
		},
	}
	return p
}

func isLocalPDFQueryPrompt(prompt string) bool {
	lower := strings.ToLower(prompt)
	hasLocalHint := strings.Contains(lower, "downloads") ||
		strings.Contains(lower, "desktop") ||
		strings.Contains(lower, "documents") ||
		strings.Contains(lower, ".pdf") ||
		strings.Contains(lower, "statement")
	if !hasLocalHint {
		return false
	}
	hasDocumentQuestion := strings.Contains(lower, "check") ||
		strings.Contains(lower, "query") ||
		strings.Contains(lower, "get ") ||
		strings.Contains(lower, "show") ||
		strings.Contains(lower, "find") ||
		strings.Contains(lower, "highest") ||
		strings.Contains(lower, "transactions") ||
		strings.Contains(lower, "vendor")
	if !hasDocumentQuestion {
		return false
	}
	return true
}

type planMemory struct {
	lastDownload  string
	lastPDF       string
	lastDocx      string
	lastImage     string
	lastText      string
	lastTable     string
	lastLocalFile string
	contextFile   string
	lastOutput    string
	lastContact   string
}

func canonicalizeStep(input commandInput, s *step, memory *planMemory) []string {
	if s.Args == nil {
		s.Args = map[string]any{}
	}

	switch s.Tool {
	case "context.resolveReference":
		copyFirstArg(s.Args, "reference", "query", "text")
		if blankArg(s.Args, "reference") {
			s.Args["reference"] = input.Prompt
		}
		if item, err := resolveContextReference(input, optionalString(*s, "reference", input.Prompt), optionalString(*s, "kind", "")); err == nil {
			s.Args["itemID"] = item.ID
			if item.Path != nil && *item.Path != "" {
				s.Args["inputPath"] = *item.Path
				memory.lastLocalFile = *item.Path
				if strings.EqualFold(item.Kind, "file") {
					memory.contextFile = *item.Path
				}
				rememberPath(*item.Path, memory)
			}
		} else if strings.Contains(err.Error(), "ambiguous context reference") {
			return []string{err.Error()}
		}
		return missingArgs(*s, "reference")
	case "context.remember", "context.listRecent", "context.clear":
		return nil
	case "browser.search":
		copyFirstArg(s.Args, "query", "url")
		if blankArg(s.Args, "query") {
			return []string{"browser.search.query"}
		}
	case "file.importLocal":
		copyFirstArg(s.Args, "sourcePath", "path", "inputPath", "url")
		originalSource := optionalString(*s, "sourcePath", "")
		if memory.contextFile != "" {
			s.Args["sourcePath"] = memory.contextFile
		} else if blankArg(s.Args, "sourcePath") {
			if resolved, err := resolveNamedPDFInAllowedRoots(input, ""); err == nil {
				s.Args["sourcePath"] = resolved
			} else if isAmbiguousLocalFileError(err) {
				return []string{err.Error()}
			}
		} else if resolved, err := resolveImportSource(input, optionalString(*s, "sourcePath", "")); err == nil {
			s.Args["sourcePath"] = resolved
		} else if isAmbiguousLocalFileError(err) {
			return []string{err.Error()}
		} else if candidate, searchErr := resolveLocalFile(input, fileSearchOptions{
			Query:           filepath.Base(originalSource),
			FolderPath:      localFileSearchFolder(input, originalSource),
			Extension:       ".pdf",
			Mode:            "best",
			IncludeManaged:  false,
			RequireUserHint: false,
		}); searchErr == nil {
			s.Args["sourcePath"] = candidate.Path
		} else if isAmbiguousLocalFileError(searchErr) {
			return []string{searchErr.Error()}
		}
		if blankArg(s.Args, "sourcePath") {
			return []string{"file.importLocal.sourcePath"}
		}
		if blankArg(s.Args, "outputPath") ||
			!strings.EqualFold(filepath.Ext(optionalString(*s, "outputPath", "")), ".pdf") ||
			outputDoesNotUseResolvedSourceName(*s) ||
			outputLooksDerivedFromGuessedSource(*s, originalSource) ||
			(memory.contextFile != "" && outputLooksDerivedFromDifferentFile(optionalString(*s, "outputPath", ""), memory.contextFile)) {
			s.Args["outputPath"] = defaultWorkspacePath(input, optionalString(*s, "sourcePath", "imported.pdf"))
		}
	case "file.list":
		copyFirstArg(s.Args, "folderPath", "path", "inputPath")
		if blankArg(s.Args, "folderPath") {
			if folder := inferAllowedFolderPath(input); folder != "" {
				s.Args["folderPath"] = folder
			}
		} else if folder, err := resolveAllowedFolder(input, optionalString(*s, "folderPath", "")); err == nil {
			s.Args["folderPath"] = folder
		}
		if blankArg(s.Args, "recursive") {
			s.Args["recursive"] = true
		}
		if ext := normalizeExtension(optionalString(*s, "extension", "")); ext != "" {
			s.Args["extension"] = ext
		}
		return missingArgs(*s, "folderPath")
	case "file.filter":
		copyFirstArg(s.Args, "nameContains", "query", "filter")
		if ext := normalizeExtension(optionalString(*s, "extension", "")); ext != "" {
			s.Args["extension"] = ext
		}
		return nil
	case "file.sort":
		if blankArg(s.Args, "sortBy") {
			if isFileRankingPrompt(input.Prompt) {
				s.Args["sortBy"] = "size"
			} else {
				s.Args["sortBy"] = "modifiedAt"
			}
		}
		if blankArg(s.Args, "descending") {
			sortBy := strings.ToLower(optionalString(*s, "sortBy", "size"))
			s.Args["descending"] = sortBy == "size" || sortBy == "modifiedat" || sortBy == "createdat"
		}
		return nil
	case "file.select":
		if blankArg(s.Args, "count") {
			s.Args["count"] = rankingCountFromPrompt(input.Prompt)
		}
		return nil
	case "answer.respond":
		return nil
	case "file.search":
		copyFirstArg(s.Args, "query", "sourcePath", "path", "inputPath", "url")
		if blankArg(s.Args, "query") {
			s.Args["query"] = localFileQueryFromPrompt(input.Prompt, optionalString(*s, "extension", ""))
		}
		if blankArg(s.Args, "folderPath") {
			if folder := inferAllowedFolderPath(input); folder != "" {
				s.Args["folderPath"] = folder
			}
		} else if folder, err := resolveAllowedFolder(input, optionalString(*s, "folderPath", "")); err == nil {
			s.Args["folderPath"] = folder
		}
		if blankArg(s.Args, "mode") {
			if isLatestFilePrompt(input.Prompt) {
				s.Args["mode"] = "latest"
			} else {
				s.Args["mode"] = "best"
			}
		}
		if ext := normalizeExtension(optionalString(*s, "extension", "")); ext != "" {
			s.Args["extension"] = ext
		}
		if candidate, err := resolveLocalFile(input, fileSearchOptions{
			Query:           optionalString(*s, "query", ""),
			FolderPath:      optionalString(*s, "folderPath", ""),
			Extension:       optionalString(*s, "extension", ""),
			Mode:            optionalString(*s, "mode", "best"),
			IncludeManaged:  true,
			RequireUserHint: true,
		}); err == nil {
			s.Args["inputPath"] = candidate.Path
		} else if strings.Contains(err.Error(), "ambiguous local file candidates") {
			return []string{err.Error()}
		}
		if optionalString(*s, "mode", "best") == "latest" {
			return missingArgs(*s, "folderPath")
		}
		return missingArgs(*s, "query")
	case "file.findLatest":
		copyFirstArg(s.Args, "folderPath", "path", "inputPath")
		if blankArg(s.Args, "extension") {
			if ext := extensionHintFromText(input.Prompt); ext != "" {
				s.Args["extension"] = ext
			}
		}
		if blankArg(s.Args, "folderPath") {
			if folder := inferAllowedFolderPath(input); folder != "" {
				s.Args["folderPath"] = folder
			}
		} else if folder, err := resolveAllowedFolder(input, optionalString(*s, "folderPath", "")); err == nil {
			s.Args["folderPath"] = folder
		}
		return missingArgs(*s, "folderPath")
	case "file.inspect", "file.readText":
		copyFirstArg(s.Args, "inputPath", "path")
		if shouldUsePreviousLocalFile(optionalString(*s, "inputPath", "")) && memory.lastLocalFile != "" {
			s.Args["inputPath"] = memory.lastLocalFile
		}
		if blankArg(s.Args, "inputPath") && memory.lastLocalFile != "" {
			s.Args["inputPath"] = memory.lastLocalFile
		}
		if s.Tool == "file.readText" && blankArg(s.Args, "outputPath") {
			inputPath := optionalString(*s, "inputPath", "")
			s.Args["outputPath"] = defaultSiblingOutput(input, inputPath, "extracted_text.json", ".text.json")
		}
		if s.Tool == "file.inspect" {
			return missingArgs(*s, "inputPath")
		}
		return missingArgs(*s, "inputPath", "outputPath")
	case "artifact.writeZip":
		copyFirstArg(s.Args, "inputPaths", "attachments", "path", "inputPath")
		if blankArg(s.Args, "outputPath") {
			s.Args["outputPath"] = defaultOutputPath(input, "selected_files.zip")
		}
		return missingArgs(*s, "outputPath")
	case "file.open":
		copyFirstArg(s.Args, "inputPath", "path", "url")
		if memory.contextFile != "" && shouldUsePreviousLocalFile(optionalString(*s, "inputPath", "")) {
			s.Args["inputPath"] = memory.contextFile
		} else if shouldUsePreviousLocalFile(optionalString(*s, "inputPath", "")) {
			if memory.lastLocalFile != "" {
				s.Args["inputPath"] = memory.lastLocalFile
			}
		} else if target := optionalString(*s, "inputPath", ""); target != "" {
			if _, err := os.Stat(expandHome(target)); err != nil && !strings.Contains(target, "://") {
				if candidate, searchErr := resolveLocalFile(input, fileSearchOptions{
					Query:           target,
					FolderPath:      inferAllowedFolderPath(input),
					Mode:            "best",
					IncludeManaged:  true,
					RequireUserHint: true,
				}); searchErr == nil {
					s.Args["inputPath"] = candidate.Path
				} else if strings.Contains(searchErr.Error(), "ambiguous local file candidates") {
					return []string{searchErr.Error()}
				}
			}
		}
		return missingArgs(*s, "inputPath")
	case "browser.open", "browser.navigate":
		copyFirstArg(s.Args, "url", "query")
		if blankArg(s.Args, "url") {
			return []string{s.Tool + ".url"}
		}
	case "browser.observe":
		copyFirstArg(s.Args, "url", "path", "inputPath")
		return nil
	case "browser.click":
		copyFirstArg(s.Args, "selector", "text", "query")
		if blankArg(s.Args, "selector") && blankArg(s.Args, "text") {
			return []string{"browser.click.selector_or_text"}
		}
	case "browser.type":
		copyFirstArg(s.Args, "selector", "path")
		if blankArg(s.Args, "selector") {
			return []string{"browser.type.selector"}
		}
		if blankArg(s.Args, "text") {
			return []string{"browser.type.text"}
		}
	case "browser.scroll", "browser.goBack":
		return nil
	case "browser.waitFor":
		if blankArg(s.Args, "selector") && blankArg(s.Args, "text") {
			s.Args["waitSeconds"] = optionalInt(*s, "waitSeconds", 3)
		}
		return nil
	case "browser.extractLinks":
		copyFirstArg(s.Args, "url", "path", "inputPath")
		if blankArg(s.Args, "url") {
			return []string{"browser.extractLinks.url"}
		}
	case "browser.screenshot":
		copyFirstArg(s.Args, "outputPath", "path")
		if blankArg(s.Args, "outputPath") {
			s.Args["outputPath"] = defaultOutputPath(input, "screenshot.png")
		}
	case "browser.download":
		copyFirstArg(s.Args, "url", "path", "inputPath")
		if blankArg(s.Args, "outputPath") {
			s.Args["outputPath"] = defaultDownloadPath(input, optionalString(*s, "url", ""))
		}
		return missingArgs(*s, "outputPath")
	case "web.download":
		copyFirstArg(s.Args, "url", "path", "inputPath")
		copyFirstArg(s.Args, "outputPath", "path")
		if blankArg(s.Args, "url") {
			return []string{"web.download.url"}
		}
		if blankArg(s.Args, "outputPath") {
			s.Args["outputPath"] = defaultDownloadPath(input, optionalString(*s, "url", ""))
		}
	case "document.verifyPdf":
		copyFirstArg(s.Args, "path", "inputPath", "outputPath")
		if memory.contextFile != "" && !isManagedPath(input, optionalString(*s, "path", "")) {
			s.Args["path"] = memory.contextFile
		} else if shouldUseRememberedPath(optionalString(*s, "path", ""), memory.lastPDF) {
			s.Args["path"] = memory.lastPDF
		}
		if blankArg(s.Args, "path") {
			return []string{"document.verifyPdf.path"}
		}
		s.Args["inputPath"] = s.Args["path"]
	case "document.extractPdfText":
		copyFirstArg(s.Args, "inputPath", "path")
		if memory.contextFile != "" && !isManagedPath(input, optionalString(*s, "inputPath", "")) {
			s.Args["inputPath"] = memory.contextFile
		} else if shouldUseRememberedPath(optionalString(*s, "inputPath", ""), memory.lastPDF) {
			s.Args["inputPath"] = memory.lastPDF
		}
		inputPath := optionalString(*s, "inputPath", "")
		s.Args["outputPath"] = normalizeExtractionOutputPath(input, inputPath, optionalString(*s, "outputPath", ""), "extracted_pdf_text.json", ".pdftext.json")
		return missingArgs(*s, "inputPath", "outputPath")
	case "document.extractText":
		copyFirstArg(s.Args, "inputPath", "path")
		if memory.contextFile != "" && !isManagedPath(input, optionalString(*s, "inputPath", "")) {
			s.Args["inputPath"] = memory.contextFile
		} else if shouldUsePreviousLocalFile(optionalString(*s, "inputPath", "")) && memory.lastLocalFile != "" {
			s.Args["inputPath"] = memory.lastLocalFile
		}
		if blankArg(s.Args, "inputPath") && memory.lastLocalFile != "" {
			s.Args["inputPath"] = memory.lastLocalFile
		}
		inputPath := optionalString(*s, "inputPath", "")
		s.Args["outputPath"] = normalizeExtractionOutputPath(input, inputPath, optionalString(*s, "outputPath", ""), "extracted_text.json", ".text.json")
		return missingArgs(*s, "inputPath", "outputPath")
	case "document.queryPdfText", "document.queryText":
		if s.Tool == "document.queryText" {
			s.Tool = "document.queryPdfText"
		}
		copyFirstArg(s.Args, "inputPath", "path")
		current := optionalString(*s, "inputPath", "")
		if shouldUseRememberedPath(current, memory.lastText) {
			s.Args["inputPath"] = memory.lastText
		} else if memory.contextFile != "" && shouldUsePreviousLocalFile(current) {
			s.Args["inputPath"] = memory.contextFile
		} else if memory.contextFile != "" && current != "" && !isManagedPath(input, current) {
			s.Args["inputPath"] = memory.contextFile
		}
		if memory.lastText != "" && looksLikePDFPath(optionalString(*s, "inputPath", "")) {
			s.Args["inputPath"] = memory.lastText
		}
		if blankArg(s.Args, "query") {
			s.Args["query"] = input.Prompt
		}
		return missingArgs(*s, "inputPath", "query")
	case "document.extractRecords":
		copyFirstArg(s.Args, "inputPath", "path")
		current := optionalString(*s, "inputPath", "")
		if shouldUseRememberedPath(current, memory.lastText) {
			s.Args["inputPath"] = memory.lastText
		} else if memory.contextFile != "" && shouldUsePreviousLocalFile(current) {
			s.Args["inputPath"] = memory.contextFile
		} else if memory.contextFile != "" && current != "" && !isManagedPath(input, current) {
			s.Args["inputPath"] = memory.contextFile
		}
		if blankArg(s.Args, "inputPath") && memory.lastLocalFile != "" {
			s.Args["inputPath"] = memory.lastLocalFile
		}
		if blankArg(s.Args, "query") {
			s.Args["query"] = input.Prompt
		}
		if blankArg(s.Args, "outputPath") {
			s.Args["outputPath"] = defaultOutputPath(input, "extracted-records.json")
		}
		return missingArgs(*s, "inputPath", "query", "outputPath")
	case "document.summarize":
		copyFirstArg(s.Args, "inputPath", "path")
		current := optionalString(*s, "inputPath", "")
		if shouldUseRememberedPath(current, memory.lastText) {
			s.Args["inputPath"] = memory.lastText
		} else if memory.contextFile != "" && shouldUsePreviousLocalFile(current) {
			s.Args["inputPath"] = memory.contextFile
		} else if memory.contextFile != "" && current != "" && !isManagedPath(input, current) {
			s.Args["inputPath"] = memory.contextFile
		}
		if memory.lastText != "" && looksLikePDFPath(optionalString(*s, "inputPath", "")) {
			s.Args["inputPath"] = memory.lastText
		}
		if blankArg(s.Args, "query") {
			s.Args["query"] = input.Prompt
		}
		return missingArgs(*s, "inputPath", "query")
	case "document.convertPdfToDocx":
		copyFirstArg(s.Args, "inputPath", "path")
		current := optionalString(*s, "inputPath", "")
		if shouldUseRememberedPath(current, memory.lastPDF) {
			s.Args["inputPath"] = memory.lastPDF
		} else if memory.contextFile != "" && shouldUsePreviousLocalFile(current) {
			s.Args["inputPath"] = memory.contextFile
		} else if memory.contextFile != "" && current != "" && !isManagedPath(input, current) {
			s.Args["inputPath"] = memory.contextFile
		}
		copyFirstArg(s.Args, "outputPath")
		if blankArg(s.Args, "outputPath") {
			inputPath := optionalString(*s, "inputPath", "")
			s.Args["outputPath"] = defaultSiblingOutput(input, inputPath, "converted.docx", ".docx")
		}
		return missingArgs(*s, "inputPath", "outputPath")
	case "document.convertDocxToPdf":
		copyFirstArg(s.Args, "inputPath", "path")
		if blankArg(s.Args, "inputPath") && memory.lastDocx != "" {
			s.Args["inputPath"] = memory.lastDocx
		}
		if blankArg(s.Args, "outputPath") {
			inputPath := optionalString(*s, "inputPath", "")
			s.Args["outputPath"] = defaultSiblingOutput(input, inputPath, "converted.pdf", ".pdf")
		}
		return missingArgs(*s, "inputPath", "outputPath")
	case "document.imageToPdf":
		copyFirstArg(s.Args, "inputPath", "path")
		if blankArg(s.Args, "inputPath") && memory.lastImage != "" {
			s.Args["inputPath"] = memory.lastImage
		}
		if blankArg(s.Args, "outputPath") {
			inputPath := optionalString(*s, "inputPath", "")
			s.Args["outputPath"] = defaultSiblingOutput(input, inputPath, "image.pdf", ".pdf")
		}
		return missingArgs(*s, "inputPath", "outputPath")
	case "data.inferTable":
		copyFirstArg(s.Args, "inputPath", "path")
		if shouldUseRememberedPath(optionalString(*s, "inputPath", ""), memory.lastText) {
			s.Args["inputPath"] = memory.lastText
		}
		if blankArg(s.Args, "inputPath") && memory.lastLocalFile != "" {
			s.Args["inputPath"] = memory.lastLocalFile
		}
		if blankArg(s.Args, "instruction") {
			s.Args["instruction"] = input.Prompt
		}
		if blankArg(s.Args, "outputPath") {
			s.Args["outputPath"] = defaultOutputPath(input, "inferred-table.json")
		}
		return missingArgs(*s, "inputPath", "instruction", "outputPath")
	case "file.verifyExists", "file.verifyNonEmpty":
		copyFirstArg(s.Args, "path", "inputPath", "outputPath")
		if blankArg(s.Args, "path") && memory.lastOutput != "" {
			s.Args["path"] = memory.lastOutput
		}
		if blankArg(s.Args, "path") {
			return []string{s.Tool + ".path"}
		}
	case "artifact.writeCsv":
		copyFirstArg(s.Args, "inputPath", "path")
		if blankArg(s.Args, "outputPath") {
			s.Args["outputPath"] = defaultOutputPath(input, "structured-output.csv")
		}
		return missingArgs(*s, "outputPath")
	case "artifact.writeJson":
		copyFirstArg(s.Args, "inputPath", "path")
		if blankArg(s.Args, "outputPath") {
			s.Args["outputPath"] = defaultOutputPath(input, "structured-output.json")
		}
		return missingArgs(*s, "outputPath")
	case "artifact.writePdf":
		copyFirstArg(s.Args, "inputPath", "path")
		if blankArg(s.Args, "outputPath") {
			s.Args["outputPath"] = defaultOutputPath(input, "pdf-query-result.pdf")
		}
		return missingArgs(*s, "outputPath")
	case "artifact.writeMarkdown":
		copyFirstArg(s.Args, "query")
		if blankArg(s.Args, "query") {
			s.Args["query"] = input.Prompt
		}
		if blankArg(s.Args, "outputPath") {
			s.Args["outputPath"] = defaultOutputPath(input, markdownFileName(input.Prompt))
		}
		return missingArgs(*s, "outputPath")
	case "contact.resolve":
		copyFirstArg(s.Args, "name", "recipient", "to", "contactName", "query")
		if blankArg(s.Args, "name") {
			s.Args["name"] = input.Prompt
		}
		return missingArgs(*s, "name")
	case "mail.composeDraft":
		attachments := stringSlice(s.Args["attachments"])
		if len(attachments) == 0 {
			if memory.lastOutput != "" {
				s.Args["attachments"] = []string{memory.lastOutput}
			} else if memory.lastDocx != "" {
				s.Args["attachments"] = []string{memory.lastDocx}
			}
		}
		return missingArgs(*s, "to", "attachments")
	case "mail.sendDraft":
		return nil
	case "message.composeDraft", "message.sendDraft":
		copyFirstArg(s.Args, "to", "recipient", "contactName", "name", "handle")
		if blankArg(s.Args, "to") && memory.lastContact != "" {
			s.Args["to"] = memory.lastContact
		}
		attachments := stringSlice(s.Args["attachments"])
		if len(attachments) == 0 && memory.lastOutput != "" {
			s.Args["attachments"] = []string{memory.lastOutput}
		}
		if s.Tool == "message.sendDraft" {
			return nil
		}
		return missingArgs(*s, "to")
	default:
		return []string{"unsupported tool: " + s.Tool}
	}
	return nil
}

func outputLooksDerivedFromGuessedSource(s step, originalSource string) bool {
	output := optionalString(s, "outputPath", "")
	resolved := optionalString(s, "sourcePath", "")
	if output == "" || originalSource == "" || resolved == "" {
		return false
	}
	originalBase := safeFileName(filepath.Base(expandHome(originalSource)))
	resolvedBase := safeFileName(filepath.Base(resolved))
	outputBase := safeFileName(filepath.Base(output))
	return originalBase != "" && resolvedBase != "" && originalBase != resolvedBase && outputBase == originalBase
}

func outputDoesNotUseResolvedSourceName(s step) bool {
	output := optionalString(s, "outputPath", "")
	resolved := optionalString(s, "sourcePath", "")
	if output == "" || resolved == "" {
		return false
	}
	return safeFileName(filepath.Base(output)) != safeFileName(filepath.Base(resolved))
}

func outputLooksDerivedFromDifferentFile(output, source string) bool {
	if output == "" || source == "" {
		return false
	}
	outputStem := strings.TrimSuffix(safeFileName(filepath.Base(output)), strings.ToLower(filepath.Ext(output)))
	sourceStem := strings.TrimSuffix(safeFileName(filepath.Base(source)), strings.ToLower(filepath.Ext(source)))
	return outputStem != "" && sourceStem != "" && !strings.Contains(outputStem, sourceStem) && !strings.Contains(sourceStem, outputStem)
}

func shouldUseRememberedPath(current, remembered string) bool {
	if remembered == "" {
		return false
	}
	if strings.TrimSpace(current) == "" {
		return true
	}
	if current == remembered {
		return false
	}
	if _, err := os.Stat(current); err == nil {
		return false
	}
	return true
}

func repairLocalImportUserMessage(input commandInput, p *plan) {
	if p == nil || p.UserMessage == "" {
		return
	}
	sourcePath := ""
	for _, s := range p.Steps {
		if s.Tool == "file.importLocal" {
			sourcePath = optionalString(s, "sourcePath", "")
			break
		}
	}
	if sourcePath == "" {
		return
	}
	repairText := func(text string) string {
		pathRE := regexp.MustCompile(`(?:~|/)[^\s,;:"']+\.pdf`)
		text = pathRE.ReplaceAllStringFunc(text, func(candidate string) string {
			expanded := expandHome(candidate)
			candidateAbs, err := filepath.Abs(expanded)
			if err != nil {
				return candidate
			}
			if candidateAbs == sourcePath {
				return candidate
			}
			for _, root := range input.AllowedReadRoots {
				rootAbs, err := filepath.Abs(expandHome(root))
				if err == nil && isUnder(candidateAbs, rootAbs) {
					return sourcePath
				}
			}
			return candidate
		})
		sourceBase := filepath.Base(sourcePath)
		sourceStem := strings.TrimSuffix(sourceBase, filepath.Ext(sourceBase))
		return regexp.MustCompile(`[A-Za-z0-9][A-Za-z0-9_-]*\.pdf`).ReplaceAllStringFunc(text, func(candidate string) string {
			candidateStem := strings.TrimSuffix(candidate, filepath.Ext(candidate))
			if candidate == sourceBase || candidateStem == "" {
				return candidate
			}
			if strings.Contains(strings.ToLower(sourceStem), strings.ToLower(candidateStem)) {
				return sourceBase
			}
			return candidate
		})
	}
	p.UserMessage = repairText(p.UserMessage)
	for i := range p.Ambiguities {
		p.Ambiguities[i] = repairText(p.Ambiguities[i])
	}
	for i := range p.VerifierExpectations {
		p.VerifierExpectations[i] = repairText(p.VerifierExpectations[i])
	}
	for i := range p.RiskNotes {
		p.RiskNotes[i] = repairText(p.RiskNotes[i])
	}
}

func repairLocalImportPathText(input commandInput, sourcePath, text string) string {
	pathRE := regexp.MustCompile(`(?:~|/)[^\s,;:"']+\.pdf`)
	return pathRE.ReplaceAllStringFunc(text, func(candidate string) string {
		expanded := expandHome(candidate)
		candidateAbs, err := filepath.Abs(expanded)
		if err != nil {
			return candidate
		}
		if candidateAbs == sourcePath {
			return candidate
		}
		for _, root := range input.AllowedReadRoots {
			rootAbs, err := filepath.Abs(expandHome(root))
			if err == nil && isUnder(candidateAbs, rootAbs) {
				return sourcePath
			}
		}
		return candidate
	})
}

func rememberStepArtifacts(s step, memory *planMemory) {
	keys := []string{"outputPath", "path", "inputPath"}
	switch s.Tool {
	case "contact.resolve":
		if contactName := optionalString(s, "name", ""); contactName != "" {
			memory.lastContact = contactName
		}
		keys = nil
	case "document.verifyPdf":
		keys = []string{"path"}
	case "document.extractPdfText":
		keys = []string{"outputPath"}
	case "document.extractText", "file.readText":
		keys = []string{"outputPath"}
	case "data.inferTable":
		keys = []string{"outputPath"}
	case "context.resolveReference", "document.queryPdfText", "document.queryText", "document.summarize", "document.extractRecords", "artifact.writeCsv", "artifact.writeJson", "artifact.writePdf", "artifact.writeMarkdown", "artifact.writeZip", "file.search", "file.importLocal", "web.download", "browser.download", "browser.screenshot", "document.convertPdfToDocx", "document.convertDocxToPdf", "document.imageToPdf":
		keys = []string{"outputPath"}
		if s.Tool == "file.search" {
			keys = []string{"inputPath"}
		} else if s.Tool == "context.resolveReference" {
			keys = []string{"inputPath", "path"}
		}
	case "file.inspect", "file.findLatest":
		keys = []string{"inputPath", "path", "folderPath"}
	}
	for _, key := range keys {
		value := optionalString(s, key, "")
		if value == "" {
			continue
		}
		rememberPath(value, memory)
		if (s.Tool == "document.extractPdfText" || s.Tool == "document.extractText" || s.Tool == "file.readText") && key == "outputPath" {
			memory.lastText = value
		}
		if s.Tool == "data.inferTable" && key == "outputPath" {
			memory.lastTable = value
		}
	}
	for _, value := range stringSlice(s.Args["attachments"]) {
		rememberPath(value, memory)
	}
}

func rememberPath(path string, memory *planMemory) {
	if path == "" {
		return
	}
	memory.lastOutput = path
	switch strings.ToLower(filepath.Ext(path)) {
	case ".pdf":
		memory.lastPDF = path
	case ".docx":
		memory.lastDocx = path
	case ".png", ".jpg", ".jpeg", ".heic", ".tiff":
		memory.lastImage = path
	case ".json":
		lower := strings.ToLower(path)
		if strings.Contains(lower, "pdftext") || strings.Contains(lower, "pdf_text") {
			memory.lastText = path
		}
		if strings.Contains(lower, "table") || strings.Contains(lower, "structured") {
			memory.lastTable = path
		}
	}
	memory.lastDownload = path
}

func copyFirstArg(args map[string]any, canonical string, aliases ...string) {
	if !blankArg(args, canonical) {
		return
	}
	for _, alias := range aliases {
		if value, ok := nonBlankArg(args, alias); ok {
			args[canonical] = value
			return
		}
	}
}

func nonBlankArg(args map[string]any, key string) (any, bool) {
	value, ok := args[key]
	if !ok || value == nil {
		return nil, false
	}
	switch typed := value.(type) {
	case string:
		return typed, strings.TrimSpace(typed) != ""
	case []any:
		return typed, len(nonEmptyStringSlice(typed)) > 0
	case []string:
		return typed, len(nonEmptyStrings(typed)) > 0
	default:
		return value, true
	}
}

func blankArg(args map[string]any, key string) bool {
	_, ok := nonBlankArg(args, key)
	return !ok
}

func missingArgs(s step, keys ...string) []string {
	var missing []string
	for _, key := range keys {
		if blankArg(s.Args, key) {
			missing = append(missing, s.Tool+"."+key)
		}
	}
	return missing
}

func defaultDownloadPath(input commandInput, rawURL string) string {
	parsed, err := url.Parse(rawURL)
	name := "download"
	if err == nil {
		if base := filepath.Base(parsed.Path); base != "." && base != "/" && base != "" {
			name = base
		}
	}
	if strings.ToLower(filepath.Ext(name)) != ".pdf" && strings.Contains(strings.ToLower(rawURL), "pdf") {
		name += ".pdf"
	}
	return defaultOutputPath(input, safeFileName(name))
}

func defaultSiblingOutput(input commandInput, inputPath, fallbackName, extension string) string {
	if inputPath == "" {
		return defaultOutputPath(input, fallbackName)
	}
	name := strings.TrimSuffix(filepath.Base(inputPath), filepath.Ext(inputPath)) + extension
	return defaultOutputPath(input, safeFileName(name))
}

func normalizeExtractionOutputPath(input commandInput, inputPath, outputPath, fallbackName, extension string) string {
	outputPath = strings.TrimSpace(outputPath)
	if outputPath == "" {
		return defaultSiblingOutput(input, inputPath, fallbackName, extension)
	}
	lower := strings.ToLower(outputPath)
	if strings.HasSuffix(lower, strings.ToLower(extension)) || filepath.Ext(lower) == ".json" {
		return outputPath
	}
	dir := filepath.Dir(outputPath)
	if dir == "." || dir == "" {
		return defaultSiblingOutput(input, inputPath, fallbackName, extension)
	}
	stem := strings.TrimSuffix(filepath.Base(outputPath), filepath.Ext(outputPath))
	if stem == "" || stem == "." {
		stem = strings.TrimSuffix(filepath.Base(inputPath), filepath.Ext(inputPath))
	}
	if stem == "" || stem == "." {
		stem = strings.TrimSuffix(fallbackName, filepath.Ext(fallbackName))
	}
	return filepath.Join(dir, safeFileName(stem+extension))
}

func defaultOutputPath(input commandInput, name string) string {
	return filepath.Join(input.OutputRoot, safeFileName(name))
}

func markdownFileName(prompt string) string {
	lower := strings.ToLower(prompt)
	name := "research-notes"
	switch {
	case strings.Contains(lower, "bangalore") || strings.Contains(lower, "bengaluru"):
		name = "bangalore-work-spots"
	case strings.Contains(lower, "hacker news"):
		name = "hacker-news-digest"
	}
	return name + ".md"
}

func defaultWorkspacePath(input commandInput, name string) string {
	return filepath.Join(input.WorkspaceRoot, safeFileName(name))
}

func safeFileName(name string) string {
	name = strings.TrimSpace(name)
	if name == "" || name == "." || name == "/" {
		return "output"
	}
	name = filepath.Base(name)
	replacer := strings.NewReplacer("/", "_", "\\", "_", ":", "_")
	return replacer.Replace(name)
}

func validateRoots(input commandInput) error {
	if input.OutputRoot == "" || input.WorkspaceRoot == "" {
		return errors.New("outputRoot and workspaceRoot are required")
	}
	return nil
}

func validateTool(tool string) error {
	for _, allowed := range allowedTools() {
		if tool == allowed {
			return nil
		}
	}
	return fmt.Errorf("unsupported tool: %s", tool)
}

func validateStepSafety(input commandInput, s step) error {
	if !strings.HasPrefix(s.Tool, "browser.") {
		return nil
	}

	checkText := strings.ToLower(strings.Join([]string{
		input.Prompt,
		optionalString(s, "url", ""),
		optionalString(s, "query", ""),
	}, " "))

	riskyPatterns := []string{
		"login",
		"log in",
		"sign in",
		"signin",
		"submit",
		"post ",
		"comment",
		"purchase",
		"payment",
		"checkout",
		"account setting",
		"account settings",
	}
	for _, pattern := range riskyPatterns {
		if strings.Contains(checkText, pattern) {
			return fmt.Errorf("%s requires confirmation or is blocked for risky browser action: %s", s.Tool, pattern)
		}
	}
	return nil
}

func allowedTools() []string {
	return []string{
		"context.resolveReference",
		"context.remember",
		"context.listRecent",
		"context.clear",
		"browser.open",
		"browser.navigate",
		"browser.observe",
		"browser.click",
		"browser.type",
		"browser.scroll",
		"browser.waitFor",
		"browser.search",
		"browser.extractLinks",
		"browser.download",
		"browser.screenshot",
		"browser.goBack",
		"web.download",
		"file.search",
		"file.findLatest",
		"file.list",
		"file.filter",
		"file.sort",
		"file.select",
		"file.open",
		"file.inspect",
		"file.readText",
		"file.importLocal",
		"document.verifyPdf",
		"document.extractText",
		"document.extractPdfText",
		"document.queryText",
		"document.queryPdfText",
		"document.summarize",
		"document.extractRecords",
		"document.convertPdfToDocx",
		"document.convertDocxToPdf",
		"document.imageToPdf",
		"data.inferTable",
		"artifact.writeCsv",
		"artifact.writeJson",
		"artifact.writePdf",
		"artifact.writeMarkdown",
		"artifact.writeZip",
		"file.verifyExists",
		"file.verifyNonEmpty",
		"contact.resolve",
		"mail.composeDraft",
		"mail.sendDraft",
		"message.composeDraft",
		"message.sendDraft",
		"answer.respond",
	}
}

func isRiskOverride(value string) bool {
	return value == "medium" || value == "high"
}

func ensureManagedPath(input commandInput, path string) error {
	clean, err := filepath.Abs(path)
	if err != nil {
		return err
	}
	outputRoot, _ := filepath.Abs(input.OutputRoot)
	workspaceRoot, _ := filepath.Abs(input.WorkspaceRoot)
	if isUnder(clean, outputRoot) || isUnder(clean, workspaceRoot) {
		return nil
	}
	return fmt.Errorf("path is outside managed roots: %s", path)
}

func isManagedPath(input commandInput, path string) bool {
	if path == "" {
		return false
	}
	clean, err := filepath.Abs(expandHome(path))
	if err != nil {
		return false
	}
	return isUnder(clean, absOrEmpty(input.OutputRoot)) || isUnder(clean, absOrEmpty(input.WorkspaceRoot))
}

func ensureAllowedReadPath(input commandInput, path string) error {
	clean, err := filepath.Abs(expandHome(path))
	if err != nil {
		return err
	}
	if isUnder(clean, absOrEmpty(input.OutputRoot)) || isUnder(clean, absOrEmpty(input.WorkspaceRoot)) {
		return nil
	}
	for _, root := range input.AllowedReadRoots {
		rootAbs, err := filepath.Abs(expandHome(root))
		if err != nil {
			continue
		}
		if isUnder(clean, rootAbs) {
			return nil
		}
	}
	return fmt.Errorf("path is outside allowed read roots: %s", path)
}

func ensureReadablePath(input commandInput, path string) error {
	if err := ensureAllowedReadPath(input, path); err != nil {
		return err
	}
	info, err := os.Stat(expandHome(path))
	if err != nil {
		return err
	}
	if info.IsDir() {
		return fmt.Errorf("expected a file, got directory: %s", path)
	}
	file, err := os.Open(expandHome(path))
	if err != nil {
		return err
	}
	return file.Close()
}

func absOrEmpty(path string) string {
	if path == "" {
		return ""
	}
	abs, err := filepath.Abs(expandHome(path))
	if err != nil {
		return ""
	}
	return abs
}

func isUnder(path, root string) bool {
	if root == "" {
		return false
	}
	rel, err := filepath.Rel(root, path)
	if err != nil {
		return false
	}
	return rel == "." || (!strings.HasPrefix(rel, "..") && !filepath.IsAbs(rel))
}

func sameExpandedPath(a, b string) bool {
	if a == "" || b == "" {
		return false
	}
	aAbs, aErr := filepath.Abs(expandHome(a))
	bAbs, bErr := filepath.Abs(expandHome(b))
	if aErr != nil || bErr != nil {
		return false
	}
	return aAbs == bAbs
}

func resolveAllowedFolder(input commandInput, folder string) (string, error) {
	folder = strings.TrimSpace(folder)
	if folder == "" {
		return "", errors.New("folderPath is required")
	}
	folderAbs, err := filepath.Abs(expandHome(folder))
	if err == nil {
		if info, statErr := os.Stat(folderAbs); statErr == nil && info.IsDir() {
			if err := ensureAllowedReadPath(input, folderAbs); err != nil {
				return "", err
			}
			return folderAbs, nil
		}
	}
	lower := strings.ToLower(strings.Trim(folder, " ~/"))
	for _, root := range input.AllowedReadRoots {
		rootAbs, err := filepath.Abs(expandHome(root))
		if err != nil {
			continue
		}
		if strings.EqualFold(filepath.Base(rootAbs), lower) {
			return rootAbs, nil
		}
	}
	return "", fmt.Errorf("folder is not an allowed readable folder: %s", folder)
}

func inferAllowedFolderPath(input commandInput) string {
	lower := strings.ToLower(input.Prompt)
	wanted := ""
	switch {
	case strings.Contains(lower, "download"):
		wanted = "downloads"
	case strings.Contains(lower, "desktop"):
		wanted = "desktop"
	case strings.Contains(lower, "document"):
		wanted = "documents"
	}
	if wanted == "" {
		return ""
	}
	for _, root := range input.AllowedReadRoots {
		rootAbs, err := filepath.Abs(expandHome(root))
		if err != nil {
			continue
		}
		if strings.EqualFold(filepath.Base(rootAbs), wanted) {
			return rootAbs
		}
	}
	return ""
}

type fileSearchOptions struct {
	Query           string
	FolderPath      string
	Extension       string
	Mode            string
	IncludeManaged  bool
	RequireUserHint bool
}

type fileSearchCandidate struct {
	Path       string
	Name       string
	Stem       string
	Extension  string
	ParentPath string
	IsDir      bool
	Size       int64
	CreatedAt  time.Time
	ModifiedAt time.Time
	LatestAt   time.Time
	IndexedAt  time.Time
	Score      int
}

type fileListOptions struct {
	FolderPath   string
	Recursive    bool
	Extension    string
	MinBytes     int64
	MaxBytes     int64
	NameContains string
}

const maxFileSearchEntries = 25000

func fileListOptionsFromStep(s step) fileListOptions {
	return fileListOptions{
		FolderPath:   optionalString(s, "folderPath", ""),
		Recursive:    optionalBool(s, "recursive", true),
		Extension:    normalizeExtension(optionalString(s, "extension", "")),
		MinBytes:     optionalInt64(s, "minBytes", 0),
		MaxBytes:     optionalInt64(s, "maxBytes", 0),
		NameContains: optionalString(s, "nameContains", optionalString(s, "filter", "")),
	}
}

func listReadableFiles(input commandInput, opts fileListOptions) ([]fileSearchCandidate, error) {
	if strings.TrimSpace(opts.FolderPath) == "" {
		opts.FolderPath = inferAllowedFolderPath(input)
	}
	folder, err := resolveAllowedFolder(input, opts.FolderPath)
	if err != nil {
		return nil, err
	}
	if opts.Extension != "" {
		opts.Extension = normalizeExtension(opts.Extension)
	}
	nameContains := strings.ToLower(strings.TrimSpace(opts.NameContains))
	indexedAt := time.Now()
	var candidates []fileSearchCandidate
	err = filepath.WalkDir(folder, func(path string, entry os.DirEntry, walkErr error) error {
		if walkErr != nil {
			return nil
		}
		if path != folder && shouldSkipFileSearchPath(path, entry) {
			if entry.IsDir() {
				return filepath.SkipDir
			}
			return nil
		}
		if entry.IsDir() {
			if path != folder && !opts.Recursive {
				return filepath.SkipDir
			}
			return nil
		}
		if opts.Extension != "" && !strings.EqualFold(filepath.Ext(entry.Name()), opts.Extension) {
			return nil
		}
		if nameContains != "" && !strings.Contains(strings.ToLower(entry.Name()), nameContains) {
			return nil
		}
		info, err := entry.Info()
		if err != nil || !info.Mode().IsRegular() {
			return nil
		}
		if opts.MinBytes > 0 && info.Size() < opts.MinBytes {
			return nil
		}
		if opts.MaxBytes > 0 && info.Size() > opts.MaxBytes {
			return nil
		}
		file, err := os.Open(path)
		if err != nil {
			return nil
		}
		_ = file.Close()
		createdAt := fileCreationTime(info)
		latestAt := createdAt
		if latestAt.IsZero() {
			latestAt = info.ModTime()
		}
		candidates = append(candidates, fileSearchCandidate{
			Path:       path,
			Name:       entry.Name(),
			Stem:       strings.TrimSuffix(entry.Name(), filepath.Ext(entry.Name())),
			Extension:  strings.ToLower(filepath.Ext(entry.Name())),
			ParentPath: filepath.Dir(path),
			IsDir:      false,
			Size:       info.Size(),
			CreatedAt:  createdAt,
			ModifiedAt: info.ModTime(),
			LatestAt:   latestAt,
			IndexedAt:  indexedAt,
			Score:      1,
		})
		if len(candidates) > maxFileSearchEntries {
			return filepath.SkipAll
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	return candidates, nil
}

func filterFileCandidates(candidates []fileSearchCandidate, s step) []fileSearchCandidate {
	extension := normalizeExtension(optionalString(s, "extension", ""))
	nameContains := strings.ToLower(strings.TrimSpace(optionalString(s, "nameContains", optionalString(s, "filter", ""))))
	minBytes := optionalInt64(s, "minBytes", 0)
	maxBytes := optionalInt64(s, "maxBytes", 0)
	var filtered []fileSearchCandidate
	for _, candidate := range candidates {
		if extension != "" && !strings.EqualFold(candidate.Extension, extension) {
			continue
		}
		if nameContains != "" && !strings.Contains(strings.ToLower(candidate.Name), nameContains) {
			continue
		}
		if minBytes > 0 && candidate.Size < minBytes {
			continue
		}
		if maxBytes > 0 && candidate.Size > maxBytes {
			continue
		}
		filtered = append(filtered, candidate)
	}
	return filtered
}

func sortFileCandidates(candidates []fileSearchCandidate, sortBy string, descending bool) {
	key := strings.ToLower(strings.TrimSpace(sortBy))
	sort.SliceStable(candidates, func(i, j int) bool {
		left := candidates[i]
		right := candidates[j]
		var less bool
		switch key {
		case "modifiedat", "modified", "mtime":
			less = left.ModifiedAt.Before(right.ModifiedAt)
		case "createdat", "created", "ctime":
			less = left.CreatedAt.Before(right.CreatedAt)
		case "name":
			less = strings.ToLower(left.Name) < strings.ToLower(right.Name)
		case "extension", "ext":
			less = left.Extension < right.Extension
		case "path":
			less = left.Path < right.Path
		case "size", "":
			fallthrough
		default:
			if left.Size == right.Size {
				less = strings.ToLower(left.Name) < strings.ToLower(right.Name)
			} else {
				less = left.Size < right.Size
			}
		}
		if descending {
			return !less && !sameFileSortValue(left, right, key)
		}
		return less
	})
}

func sameFileSortValue(left, right fileSearchCandidate, key string) bool {
	switch key {
	case "modifiedat", "modified", "mtime":
		return left.ModifiedAt.Equal(right.ModifiedAt)
	case "createdat", "created", "ctime":
		return left.CreatedAt.Equal(right.CreatedAt)
	case "name":
		return strings.EqualFold(left.Name, right.Name)
	case "extension", "ext":
		return strings.EqualFold(left.Extension, right.Extension)
	case "path":
		return left.Path == right.Path
	case "size", "":
		fallthrough
	default:
		return left.Size == right.Size && strings.EqualFold(left.Name, right.Name)
	}
}

func fileCandidatePaths(candidates []fileSearchCandidate) []string {
	paths := make([]string, 0, len(candidates))
	for _, candidate := range candidates {
		paths = append(paths, candidate.Path)
	}
	return paths
}

func formatSelectedFiles(candidates []fileSearchCandidate) string {
	if len(candidates) == 0 {
		return "Selected 0 files."
	}
	lines := []string{fmt.Sprintf("Selected %d file(s):", len(candidates))}
	for i, candidate := range candidates {
		lines = append(lines, fmt.Sprintf("%d. %s — %s", i+1, candidate.Name, formatBytes(candidate.Size)))
	}
	return strings.Join(lines, "\n")
}

func formatFileSelectionAnswer(input commandInput, candidates []fileSearchCandidate) string {
	_ = input
	if len(candidates) == 0 {
		return ""
	}
	if len(candidates) == 1 {
		candidate := candidates[0]
		return fmt.Sprintf("Largest file: %s\nSize: %s\nPath: %s", candidate.Name, formatBytes(candidate.Size), candidate.Path)
	}
	lines := []string{fmt.Sprintf("Top %d largest files:", len(candidates))}
	for i, candidate := range candidates {
		lines = append(lines, fmt.Sprintf("%d. %s — %s — %s", i+1, candidate.Name, formatBytes(candidate.Size), candidate.Path))
	}
	return strings.Join(lines, "\n")
}

func formatLatestFileAnswer(path string) string {
	info, err := os.Stat(expandHome(path))
	if err != nil {
		return "File: " + path
	}
	return fmt.Sprintf(
		"Latest file: %s\nModified: %s\nSize: %s\nPath: %s",
		filepath.Base(path),
		info.ModTime().Format("2006-01-02 15:04"),
		formatBytes(info.Size()),
		path,
	)
}

func formatBytes(size int64) string {
	const unit = 1024
	if size < unit {
		return fmt.Sprintf("%d B", size)
	}
	value := float64(size)
	units := []string{"KB", "MB", "GB", "TB"}
	for _, suffix := range units {
		value = value / unit
		if value < unit {
			return fmt.Sprintf("%.1f %s", value, suffix)
		}
	}
	return fmt.Sprintf("%.1f PB", value/unit)
}

func fileCandidatesForZip(input commandInput, s step, state *executionState) ([]fileSearchCandidate, error) {
	var paths []string
	paths = append(paths, stringSlice(s.Args["inputPaths"])...)
	paths = append(paths, stringSlice(s.Args["attachments"])...)
	if len(paths) == 0 && len(state.selectedFiles) > 0 {
		return state.selectedFiles, nil
	}
	if len(paths) == 0 {
		return nil, errors.New("artifact.writeZip needs selected files or inputPaths")
	}
	candidates := make([]fileSearchCandidate, 0, len(paths))
	for _, path := range paths {
		if shouldUsePreviousLocalFile(path) && state.lastLocalFile != "" {
			path = state.lastLocalFile
		}
		if err := ensureReadablePath(input, path); err != nil {
			return nil, err
		}
		info, err := os.Stat(expandHome(path))
		if err != nil {
			return nil, err
		}
		candidates = append(candidates, fileSearchCandidate{
			Path:       absOrEmpty(path),
			Name:       filepath.Base(path),
			Stem:       strings.TrimSuffix(filepath.Base(path), filepath.Ext(path)),
			Extension:  strings.ToLower(filepath.Ext(path)),
			ParentPath: filepath.Dir(absOrEmpty(path)),
			Size:       info.Size(),
			CreatedAt:  fileCreationTime(info),
			ModifiedAt: info.ModTime(),
		})
	}
	return candidates, nil
}

func writeZipArchive(output string, files []fileSearchCandidate) error {
	if len(files) == 0 {
		return errors.New("no files selected for zip archive")
	}
	if err := os.MkdirAll(filepath.Dir(output), 0o755); err != nil {
		return err
	}
	out, err := os.Create(output)
	if err != nil {
		return err
	}
	defer out.Close()
	writer := zip.NewWriter(out)
	defer writer.Close()

	usedNames := map[string]int{}
	for _, candidate := range files {
		path := expandHome(candidate.Path)
		info, err := os.Stat(path)
		if err != nil {
			return err
		}
		if !info.Mode().IsRegular() {
			return fmt.Errorf("zip only supports regular files: %s", path)
		}
		in, err := os.Open(path)
		if err != nil {
			return err
		}
		archiveName := uniqueArchiveName(filepath.Base(path), usedNames)
		header, err := zip.FileInfoHeader(info)
		if err != nil {
			_ = in.Close()
			return err
		}
		header.Name = archiveName
		header.Method = zip.Deflate
		entry, err := writer.CreateHeader(header)
		if err != nil {
			_ = in.Close()
			return err
		}
		if _, err := io.Copy(entry, in); err != nil {
			_ = in.Close()
			return err
		}
		if err := in.Close(); err != nil {
			return err
		}
	}
	return nil
}

func uniqueArchiveName(name string, used map[string]int) string {
	name = safeFileName(name)
	count := used[name]
	used[name] = count + 1
	if count == 0 {
		return name
	}
	ext := filepath.Ext(name)
	stem := strings.TrimSuffix(name, ext)
	return fmt.Sprintf("%s-%d%s", stem, count+1, ext)
}

func resolveLocalFile(input commandInput, opts fileSearchOptions) (fileSearchCandidate, error) {
	candidates, err := searchLocalFiles(input, opts)
	if err != nil {
		return fileSearchCandidate{}, err
	}
	if len(candidates) == 0 {
		return fileSearchCandidate{}, errors.New("no matching local files found in allowed roots")
	}
	sortFileSearchCandidates(candidates)
	if len(candidates) > 1 && opts.Mode != "latest" && ambiguousFileSearch(candidates[0], candidates[1]) {
		return fileSearchCandidate{}, fmt.Errorf("ambiguous local file candidates: %s", candidateNames(candidates, 3))
	}
	return candidates[0], nil
}

func searchLocalFiles(input commandInput, opts fileSearchOptions) ([]fileSearchCandidate, error) {
	opts.Extension = normalizeExtension(opts.Extension)
	if opts.Extension == "" {
		if ext := extensionHintFromText(opts.Query); ext != "" {
			opts.Extension = ext
		} else if ext := extensionHintFromText(input.Prompt); ext != "" {
			opts.Extension = ext
		}
	}
	if opts.Mode == "" {
		opts.Mode = "best"
	}
	query := strings.TrimSpace(opts.Query)
	if query == "" {
		query = localFileQueryFromPrompt(input.Prompt, opts.Extension)
	}
	tokens := fileSearchTokens(query)
	roots, err := fileSearchRoots(input, opts)
	if err != nil {
		return nil, err
	}
	if opts.RequireUserHint && len(tokens) == 0 && opts.Mode != "latest" && opts.Extension == "" {
		return nil, errors.New("file search needs a filename token, extension, or latest-file request")
	}
	if opts.Mode == "latest" && len(tokens) == 0 {
		if candidate, ok := spotlightLatestReadableFile(input, roots, opts); ok {
			return []fileSearchCandidate{candidate}, nil
		}
	}

	var candidates []fileSearchCandidate
	indexedAt := time.Now()
	seen := map[string]bool{}
	for _, root := range roots {
		rootAbs, err := filepath.Abs(expandHome(root))
		if err != nil {
			continue
		}
		_ = filepath.WalkDir(rootAbs, func(path string, entry os.DirEntry, walkErr error) error {
			if walkErr != nil {
				return nil
			}
			if path != rootAbs && shouldSkipFileSearchPath(path, entry) {
				if entry.IsDir() {
					return filepath.SkipDir
				}
				return nil
			}
			if entry.IsDir() {
				return nil
			}
			if seen[path] {
				return nil
			}
			seen[path] = true
			if opts.Extension != "" && !strings.EqualFold(filepath.Ext(entry.Name()), opts.Extension) {
				return nil
			}
			info, err := entry.Info()
			if err != nil || !info.Mode().IsRegular() {
				return nil
			}
			file, err := os.Open(path)
			if err != nil {
				return nil
			}
			_ = file.Close()
			createdAt := fileCreationTime(info)
			latestAt := createdAt
			if latestAt.IsZero() {
				latestAt = info.ModTime()
			}
			candidate := fileSearchCandidate{
				Path:       path,
				Name:       entry.Name(),
				Stem:       strings.TrimSuffix(entry.Name(), filepath.Ext(entry.Name())),
				Extension:  strings.ToLower(filepath.Ext(entry.Name())),
				ParentPath: filepath.Dir(path),
				IsDir:      false,
				Size:       info.Size(),
				CreatedAt:  createdAt,
				ModifiedAt: info.ModTime(),
				LatestAt:   latestAt,
				IndexedAt:  indexedAt,
			}
			candidate.Score = fileSearchScore(candidate, tokens, query, opts)
			if candidate.Score <= 0 {
				return nil
			}
			candidates = append(candidates, candidate)
			if opts.Mode != "latest" && len(candidates) > maxFileSearchEntries {
				return filepath.SkipAll
			}
			return nil
		})
	}
	if opts.Mode == "latest" && len(candidates) <= maxFileSearchEntries {
		enrichLatestFileTimes(candidates)
	}
	return candidates, nil
}

func fileSearchRoots(input commandInput, opts fileSearchOptions) ([]string, error) {
	if strings.TrimSpace(opts.FolderPath) != "" {
		folder, err := resolveAllowedFolder(input, opts.FolderPath)
		if err != nil {
			return nil, err
		}
		return []string{folder}, nil
	}
	var roots []string
	add := func(path string) {
		path = absOrEmpty(path)
		if path == "" {
			return
		}
		info, err := os.Stat(path)
		if err != nil || !info.IsDir() || containsString(roots, path) {
			return
		}
		roots = append(roots, path)
	}
	for _, root := range input.AllowedReadRoots {
		add(root)
	}
	if opts.IncludeManaged {
		add(input.WorkspaceRoot)
		add(input.OutputRoot)
	}
	if len(roots) == 0 {
		return nil, errors.New("no allowed roots available for file search")
	}
	return roots, nil
}

func shouldSkipFileSearchPath(path string, entry os.DirEntry) bool {
	name := entry.Name()
	if strings.HasPrefix(name, ".") {
		return true
	}
	lower := strings.ToLower(name)
	if entry.IsDir() {
		switch lower {
		case ".git", "node_modules", "__pycache__", "deriveddata":
			return true
		}
		switch strings.ToLower(filepath.Ext(name)) {
		case ".app", ".framework", ".bundle", ".pkg", ".xcodeproj", ".xcworkspace", ".playground":
			return true
		}
	}
	return false
}

func fileSearchScore(candidate fileSearchCandidate, tokens []string, query string, opts fileSearchOptions) int {
	if len(tokens) == 0 {
		if opts.Mode == "latest" || opts.Extension != "" {
			return 1
		}
		return 0
	}
	name := strings.ToLower(candidate.Name)
	stem := strings.ToLower(candidate.Stem)
	fullPath := strings.ToLower(candidate.Path)
	query = strings.ToLower(strings.TrimSpace(query))
	score := 0
	if query != "" {
		switch {
		case stem == query || name == query:
			score += 1000
		case strings.HasPrefix(stem, query) || strings.HasPrefix(name, query):
			score += 700
		case strings.Contains(stem, query) || strings.Contains(name, query):
			score += 400
		case strings.Contains(fullPath, query):
			score += 150
		}
	}
	if opts.Extension != "" && strings.EqualFold(candidate.Extension, opts.Extension) {
		score += 120
	}
	acronym := acronymFor(candidate.Stem)
	for _, token := range tokens {
		switch {
		case stem == token || name == token:
			score += 180
		case strings.HasPrefix(stem, token) || strings.HasPrefix(name, token):
			score += 110
		case strings.Contains(stem, token) || strings.Contains(name, token):
			score += 55 + len(token)
		case strings.Contains(fullPath, token):
			score += 24
		case acronym == token:
			score += 80
		case strings.HasPrefix(acronym, token):
			score += 40
		case fuzzySubsequence(token, stem):
			score += 16
		}
	}
	if regexp.MustCompile(`-\d+$`).MatchString(stem) {
		score -= 5
	}
	return score
}

func sortFileSearchCandidates(candidates []fileSearchCandidate) {
	sort.Slice(candidates, func(i, j int) bool {
		if candidates[i].Score != candidates[j].Score {
			return candidates[i].Score > candidates[j].Score
		}
		if !candidates[i].LatestAt.Equal(candidates[j].LatestAt) {
			return candidates[i].LatestAt.After(candidates[j].LatestAt)
		}
		if !candidates[i].ModifiedAt.Equal(candidates[j].ModifiedAt) {
			return candidates[i].ModifiedAt.After(candidates[j].ModifiedAt)
		}
		if candidates[i].Size != candidates[j].Size {
			return candidates[i].Size > candidates[j].Size
		}
		return candidates[i].Path < candidates[j].Path
	})
}

func spotlightLatestReadableFile(input commandInput, roots []string, opts fileSearchOptions) (fileSearchCandidate, bool) {
	if _, err := exec.LookPath("mdfind"); err != nil {
		return fileSearchCandidate{}, false
	}
	predicates := []string{
		"kMDItemDateAdded >= $time.now(-86400)",
		"kMDItemDateAdded >= $time.now(-604800)",
		"kMDItemDateAdded >= $time.now(-2592000)",
		"kMDItemDateAdded >= $time.now(-31536000)",
	}
	for _, predicate := range predicates {
		var candidates []fileSearchCandidate
		for _, root := range roots {
			rootAbs := absOrEmpty(root)
			if rootAbs == "" {
				continue
			}
			output, err := exec.Command("mdfind", "-0", "-onlyin", rootAbs, predicate).Output()
			if err != nil {
				continue
			}
			for _, rawPath := range bytes.Split(output, []byte{0}) {
				path := strings.TrimSpace(string(rawPath))
				if path == "" {
					continue
				}
				candidate, ok := fileSearchCandidateFromPath(input, path, opts, time.Now())
				if ok {
					candidates = append(candidates, candidate)
				}
			}
		}
		if len(candidates) == 0 {
			continue
		}
		enrichLatestFileTimes(candidates)
		sortFileSearchCandidates(candidates)
		return candidates[0], true
	}
	return fileSearchCandidate{}, false
}

func fileSearchCandidateFromPath(input commandInput, path string, opts fileSearchOptions, indexedAt time.Time) (fileSearchCandidate, bool) {
	pathAbs, err := filepath.Abs(expandHome(path))
	if err != nil {
		return fileSearchCandidate{}, false
	}
	if err := ensureAllowedReadPath(input, pathAbs); err != nil {
		return fileSearchCandidate{}, false
	}
	info, err := os.Stat(pathAbs)
	if err != nil || info.IsDir() || !info.Mode().IsRegular() {
		return fileSearchCandidate{}, false
	}
	if shouldSkipFileSearchCandidatePath(pathAbs) {
		return fileSearchCandidate{}, false
	}
	if opts.Extension != "" && !strings.EqualFold(filepath.Ext(pathAbs), opts.Extension) {
		return fileSearchCandidate{}, false
	}
	file, err := os.Open(pathAbs)
	if err != nil {
		return fileSearchCandidate{}, false
	}
	_ = file.Close()
	createdAt := fileCreationTime(info)
	latestAt := createdAt
	if latestAt.IsZero() {
		latestAt = info.ModTime()
	}
	candidate := fileSearchCandidate{
		Path:       pathAbs,
		Name:       filepath.Base(pathAbs),
		Stem:       strings.TrimSuffix(filepath.Base(pathAbs), filepath.Ext(pathAbs)),
		Extension:  strings.ToLower(filepath.Ext(pathAbs)),
		ParentPath: filepath.Dir(pathAbs),
		IsDir:      false,
		Size:       info.Size(),
		CreatedAt:  createdAt,
		ModifiedAt: info.ModTime(),
		LatestAt:   latestAt,
		IndexedAt:  indexedAt,
	}
	candidate.Score = 1
	return candidate, true
}

func shouldSkipFileSearchCandidatePath(path string) bool {
	for _, part := range strings.Split(filepath.Clean(path), string(os.PathSeparator)) {
		if part == "" {
			continue
		}
		lower := strings.ToLower(part)
		if strings.HasPrefix(part, ".") {
			return true
		}
		switch lower {
		case ".git", "node_modules", "__pycache__", "deriveddata":
			return true
		}
		switch strings.ToLower(filepath.Ext(part)) {
		case ".app", ".framework", ".bundle", ".pkg", ".xcodeproj", ".xcworkspace", ".playground":
			return true
		}
	}
	return false
}

func enrichLatestFileTimes(candidates []fileSearchCandidate) {
	if len(candidates) == 0 {
		return
	}
	if _, err := exec.LookPath("mdls"); err != nil {
		return
	}
	const batchSize = 100
	for start := 0; start < len(candidates); start += batchSize {
		end := start + batchSize
		if end > len(candidates) {
			end = len(candidates)
		}
		args := []string{"-raw", "-name", "kMDItemDateAdded"}
		for _, candidate := range candidates[start:end] {
			args = append(args, candidate.Path)
		}
		output, err := exec.Command("mdls", args...).Output()
		if err != nil {
			continue
		}
		values := bytes.Split(output, []byte{0})
		for offset := 0; offset < end-start && offset < len(values); offset++ {
			if addedAt := parseSpotlightDateAdded(string(values[offset])); !addedAt.IsZero() {
				candidates[start+offset].LatestAt = addedAt
			}
		}
	}
}

func parseSpotlightDateAdded(value string) time.Time {
	value = strings.TrimSpace(strings.TrimRight(value, "\x00"))
	if value == "" || value == "(null)" {
		return time.Time{}
	}
	parsed, err := time.Parse("2006-01-02 15:04:05 -0700", value)
	if err != nil {
		return time.Time{}
	}
	return parsed
}

func fileCreationTime(info os.FileInfo) time.Time {
	if info == nil || info.Sys() == nil {
		return time.Time{}
	}
	value := reflect.ValueOf(info.Sys())
	if value.Kind() == reflect.Pointer {
		if value.IsNil() {
			return time.Time{}
		}
		value = value.Elem()
	}
	if !value.IsValid() {
		return time.Time{}
	}
	for _, fieldName := range []string{"Birthtimespec", "Birthtim", "Btime"} {
		if t := timeFromStatTimespec(value.FieldByName(fieldName)); !t.IsZero() {
			return t
		}
	}
	return time.Time{}
}

func timeFromStatTimespec(value reflect.Value) time.Time {
	if !value.IsValid() {
		return time.Time{}
	}
	if value.Kind() == reflect.Pointer {
		if value.IsNil() {
			return time.Time{}
		}
		value = value.Elem()
	}
	sec, ok := intField(value, "Sec", "Tv_sec")
	if !ok || sec <= 0 {
		return time.Time{}
	}
	nsec, _ := intField(value, "Nsec", "Tv_nsec")
	return time.Unix(sec, nsec)
}

func intField(value reflect.Value, names ...string) (int64, bool) {
	for _, name := range names {
		field := value.FieldByName(name)
		if !field.IsValid() {
			continue
		}
		switch field.Kind() {
		case reflect.Int, reflect.Int8, reflect.Int16, reflect.Int32, reflect.Int64:
			return field.Int(), true
		case reflect.Uint, reflect.Uint8, reflect.Uint16, reflect.Uint32, reflect.Uint64:
			return int64(field.Uint()), true
		}
	}
	return 0, false
}

func ambiguousFileSearch(first, second fileSearchCandidate) bool {
	if isNumberedCopyCandidate(second) && !isNumberedCopyCandidate(first) {
		return false
	}
	diff := first.Score - second.Score
	if diff == 0 {
		return true
	}
	return first.Score < 900 && diff <= 25
}

func isNumberedCopyCandidate(candidate fileSearchCandidate) bool {
	return regexp.MustCompile(`-\d+$`).MatchString(strings.ToLower(candidate.Stem))
}

func candidateNames(candidates []fileSearchCandidate, limit int) string {
	var names []string
	for i, candidate := range candidates {
		if i >= limit {
			break
		}
		names = append(names, candidate.Name)
	}
	return strings.Join(names, ", ")
}

func fileSearchTokens(query string) []string {
	var tokens []string
	add := func(token string) {
		token = strings.ToLower(strings.Trim(token, " .,_-\"'`"))
		token = strings.TrimPrefix(token, ".")
		if len(token) < 2 || isFileSearchStopword(token) {
			return
		}
		if !containsString(tokens, token) {
			tokens = append(tokens, token)
		}
	}
	for _, token := range regexp.MustCompile(`[A-Za-z0-9][A-Za-z0-9._-]*`).FindAllString(query, -1) {
		add(token)
		add(strings.TrimSuffix(token, filepath.Ext(token)))
		for _, part := range strings.FieldsFunc(token, func(r rune) bool { return r == '_' || r == '-' || r == '.' }) {
			add(part)
		}
	}
	return tokens
}

func isFileSearchStopword(token string) bool {
	switch token {
	case "a", "an", "the", "file", "folder", "called", "named", "open", "find", "latest", "newest", "recent", "most", "in", "from", "downloads", "desktop", "documents", "download", "document", "check", "get", "show", "query", "highest", "transactions", "transaction", "vendor", "user", "pdf", "csv", "docx", "txt":
		return true
	default:
		return false
	}
}

func localFileQueryFromPrompt(prompt, extension string) string {
	var kept []string
	for _, token := range fileSearchTokens(prompt) {
		if normalizeExtension(token) == normalizeExtension(extension) {
			continue
		}
		kept = append(kept, token)
	}
	return strings.Join(kept, " ")
}

func normalizeExtension(ext string) string {
	ext = strings.ToLower(strings.TrimSpace(ext))
	if ext == "" {
		return ""
	}
	ext = strings.TrimPrefix(ext, ".")
	switch ext {
	case "pdf", "csv", "docx", "doc", "txt", "md", "png", "jpg", "jpeg":
		return "." + ext
	default:
		if strings.Contains(ext, "/") || strings.Contains(ext, " ") {
			return ""
		}
		return "." + ext
	}
}

func extensionHintFromText(text string) string {
	extRE := regexp.MustCompile(`(?i)(^|[^a-z0-9])\.?(pdf|csv|docx|doc|txt|md|png|jpe?g)($|[^a-z0-9])`)
	match := extRE.FindStringSubmatch(text)
	if len(match) < 3 {
		return ""
	}
	return normalizeExtension(match[2])
}

func acronymFor(value string) string {
	var builder strings.Builder
	for _, part := range strings.FieldsFunc(value, func(r rune) bool {
		return r == '_' || r == '-' || r == '.' || r == ' '
	}) {
		if part == "" {
			continue
		}
		builder.WriteByte(strings.ToLower(part)[0])
	}
	return builder.String()
}

func fuzzySubsequence(pattern, value string) bool {
	if len(pattern) < 3 {
		return false
	}
	i := 0
	for _, r := range value {
		if i < len(pattern) && byte(r) == pattern[i] {
			i++
		}
	}
	return i == len(pattern)
}

func isLatestFilePrompt(prompt string) bool {
	lower := strings.ToLower(prompt)
	return strings.Contains(lower, "latest") ||
		strings.Contains(lower, "newest") ||
		strings.Contains(lower, "most recent")
}

func findLatestReadableFile(input commandInput, folder string) (string, error) {
	return findLatestReadableFileWithExtension(input, folder, "")
}

func findLatestReadableFileWithExtension(input commandInput, folder, extension string) (string, error) {
	candidate, err := resolveLocalFile(input, fileSearchOptions{
		FolderPath:      folder,
		Extension:       extension,
		Mode:            "latest",
		IncludeManaged:  false,
		RequireUserHint: false,
	})
	if err != nil {
		return "", err
	}
	return candidate.Path, nil
}

func findLatestReadableFileInfo(input commandInput, folder string) (fileSearchCandidate, error) {
	return resolveLocalFile(input, fileSearchOptions{
		FolderPath:      folder,
		Mode:            "latest",
		IncludeManaged:  false,
		RequireUserHint: false,
	})
}

func latestPDFAlternative(input commandInput, folder string, latest fileSearchCandidate) (string, bool) {
	if strings.EqualFold(latest.Extension, ".pdf") {
		return "", false
	}
	pdf, err := resolveLocalFile(input, fileSearchOptions{
		FolderPath:      folder,
		Extension:       ".pdf",
		Mode:            "latest",
		IncludeManaged:  false,
		RequireUserHint: false,
	})
	if err != nil || pdf.Path == latest.Path {
		return "", false
	}
	diff := latest.LatestAt.Sub(pdf.LatestAt)
	if diff < 0 {
		diff = -diff
	}
	return pdf.Path, diff <= 24*time.Hour
}

func shouldUsePreviousLocalFile(value string) bool {
	value = strings.ToLower(strings.TrimSpace(value))
	return value == "" ||
		strings.Contains(value, "previous") ||
		strings.Contains(value, "resolved file") ||
		strings.Contains(value, "this file") ||
		strings.Contains(value, "that file") ||
		strings.Contains(value, "active file") ||
		strings.Contains(value, "latest file") ||
		strings.Contains(value, "newest file") ||
		strings.Contains(value, "most recent file")
}

func resolveLockedContextPath(input commandInput, state *executionState, current string) string {
	current = strings.TrimSpace(current)
	if state == nil || state.lockedContextFile == "" {
		return current
	}
	if shouldUsePreviousLocalFile(current) {
		return state.lockedContextFile
	}
	if !sameExpandedPath(current, state.lockedContextFile) && !isManagedPath(input, current) {
		return state.lockedContextFile
	}
	return current
}

func importLocalFile(input commandInput, source, output string) error {
	source = strings.TrimSpace(source)
	if source == "" {
		return errors.New("sourcePath is required")
	}
	sourceAbs, err := resolveImportSource(input, source)
	if err != nil {
		return err
	}
	outputAbs, err := filepath.Abs(output)
	if err != nil {
		return err
	}
	if err := ensureManagedPath(input, outputAbs); err != nil {
		return err
	}
	if !strings.EqualFold(filepath.Ext(sourceAbs), ".pdf") {
		return fmt.Errorf("file.importLocal only supports explicit local PDF imports in v1: %s", source)
	}
	if !explicitlyMentioned(input.Prompt, source) &&
		!explicitlyMentioned(input.Prompt, sourceAbs) &&
		!isAllowedMentionedLocalFile(input, sourceAbs) &&
		!isRecentContextFile(input, sourceAbs) {
		return errors.New("file.importLocal sourcePath must be explicitly present in the user prompt or resolve to a named PDF under an allowed input folder")
	}
	if err := verifyPDF(sourceAbs); err != nil {
		return fmt.Errorf("source PDF is invalid: %w", err)
	}
	if err := os.MkdirAll(filepath.Dir(outputAbs), 0o755); err != nil {
		return err
	}
	inputFile, err := os.Open(sourceAbs)
	if err != nil {
		return err
	}
	defer inputFile.Close()
	outputFile, err := os.Create(outputAbs)
	if err != nil {
		return err
	}
	defer outputFile.Close()
	if _, err := io.Copy(outputFile, inputFile); err != nil {
		return err
	}
	return verifyPDF(outputAbs)
}

func resolveImportSource(input commandInput, source string) (string, error) {
	source = expandHome(source)
	sourceAbs, err := filepath.Abs(source)
	if err != nil {
		return "", err
	}
	if _, err := os.Stat(sourceAbs); err == nil {
		if err := ensureAllowedReadPath(input, sourceAbs); err != nil {
			return "", err
		}
		return sourceAbs, nil
	}
	if resolved, err := resolveNamedPDFInAllowedRoots(input, source); err == nil {
		return resolved, nil
	}
	return "", fmt.Errorf("source file does not exist or is not under allowed input folders: %s", source)
}

func expandHome(path string) string {
	if strings.HasPrefix(path, "~") {
		home, err := os.UserHomeDir()
		if err == nil {
			return filepath.Join(home, strings.TrimPrefix(strings.TrimPrefix(path, "~/"), "~"))
		}
	}
	return path
}

func resolveNamedPDFInAllowedRoots(input commandInput, source string) (string, error) {
	names := localPDFNameCandidates(input.Prompt, source)
	for _, root := range input.AllowedReadRoots {
		root = expandHome(root)
		rootAbs, err := filepath.Abs(root)
		if err != nil {
			continue
		}
		for _, name := range names {
			candidate := filepath.Join(rootAbs, name)
			if !isUnder(candidate, rootAbs) {
				continue
			}
			if strings.HasPrefix(filepath.Base(candidate), ".") {
				continue
			}
			if _, err := os.Stat(candidate); err == nil {
				return candidate, nil
			}
		}
	}
	if matched, err := searchAllowedRootsForPDF(input, source); err == nil {
		return matched, nil
	} else if isAmbiguousLocalFileError(err) {
		return "", err
	}
	return "", errors.New("no named PDF found in allowed roots")
}

func isAmbiguousLocalFileError(err error) bool {
	if err == nil {
		return false
	}
	message := err.Error()
	return strings.Contains(message, "ambiguous local file candidates") ||
		strings.Contains(message, "ambiguous local PDF candidates")
}

func localFileSearchFolder(input commandInput, source string) string {
	source = strings.TrimSpace(expandHome(source))
	if source != "" {
		dir := filepath.Dir(source)
		if dir != "." && dir != string(filepath.Separator) {
			if _, err := resolveAllowedFolder(input, dir); err == nil {
				return dir
			}
		}
	}
	return inferAllowedFolderPath(input)
}

func searchAllowedRootsForPDF(input commandInput, source string) (string, error) {
	query := strings.Join(localPDFSearchTokens(input.Prompt, source), " ")
	if strings.TrimSpace(query) == "" {
		return "", errors.New("no local PDF search tokens")
	}
	candidate, err := resolveLocalFile(input, fileSearchOptions{
		Query:           query,
		Extension:       ".pdf",
		Mode:            "best",
		IncludeManaged:  false,
		RequireUserHint: true,
	})
	if err != nil {
		return "", err
	}
	return candidate.Path, nil
}

type localPDFMatch struct {
	path    string
	score   int
	modTime time.Time
}

func localPDFSearchTokens(prompt, source string) []string {
	var tokens []string
	add := func(token string) {
		token = strings.ToLower(strings.TrimSpace(token))
		token = strings.TrimSuffix(token, ".pdf")
		if len(token) < 4 {
			return
		}
		switch token {
		case "users", "sumant", "downloads", "desktop", "documents", "library", "statement", "transactions", "highest", "vendor", "check", "file", "pdf":
			return
		}
		if !containsString(tokens, token) {
			tokens = append(tokens, token)
		}
	}
	for _, value := range []string{filepath.Base(source), prompt} {
		for _, token := range regexp.MustCompile(`[A-Za-z0-9][A-Za-z0-9_-]*`).FindAllString(value, -1) {
			add(token)
			for _, part := range strings.FieldsFunc(token, func(r rune) bool { return r == '_' || r == '-' }) {
				add(part)
			}
		}
	}
	return tokens
}

func localPDFMatchScore(name string, tokens []string) int {
	lower := strings.ToLower(strings.TrimSuffix(name, filepath.Ext(name)))
	score := 0
	for _, token := range tokens {
		switch {
		case lower == token:
			score += 100
		case strings.Contains(lower, token):
			score += 25 + len(token)
		}
	}
	if regexp.MustCompile(`-\d+$`).MatchString(lower) {
		score -= 5
	}
	return score
}

func sortLocalPDFMatches(matches []localPDFMatch) {
	sort.Slice(matches, func(i, j int) bool {
		if matches[i].score != matches[j].score {
			return matches[i].score > matches[j].score
		}
		copySuffix := regexp.MustCompile(`-\d+\.pdf$`)
		iCopy := copySuffix.MatchString(strings.ToLower(filepath.Base(matches[i].path)))
		jCopy := copySuffix.MatchString(strings.ToLower(filepath.Base(matches[j].path)))
		if iCopy != jCopy {
			return !iCopy
		}
		if !matches[i].modTime.Equal(matches[j].modTime) {
			return matches[i].modTime.After(matches[j].modTime)
		}
		return matches[i].path < matches[j].path
	})
}

func localPDFNameCandidates(prompt, source string) []string {
	var candidates []string
	add := func(name string) {
		name = strings.Trim(strings.TrimSpace(name), `"'`)
		if name == "" || name == "." || strings.Contains(name, "/") {
			return
		}
		if !strings.EqualFold(filepath.Ext(name), ".pdf") {
			name += ".pdf"
		}
		if !containsString(candidates, name) {
			candidates = append(candidates, name)
		}
	}

	add(filepath.Base(source))
	tokenRE := regexp.MustCompile(`[A-Za-z0-9][A-Za-z0-9._-]*`)
	for _, token := range tokenRE.FindAllString(prompt, -1) {
		lower := strings.ToLower(token)
		if strings.Contains(lower, ".pdf") ||
			strings.Contains(lower, "_") ||
			strings.Contains(lower, "-") ||
			strings.Contains(lower, "statement") ||
			strings.Contains(lower, "northstar") {
			add(token)
		}
	}
	return candidates
}

func isAllowedMentionedLocalFile(input commandInput, sourceAbs string) bool {
	sourceAbs, _ = filepath.Abs(sourceAbs)
	underAllowedRoot := false
	for _, root := range input.AllowedReadRoots {
		rootAbs, err := filepath.Abs(expandHome(root))
		if err != nil {
			continue
		}
		if isUnder(sourceAbs, rootAbs) {
			underAllowedRoot = true
			break
		}
	}
	if !underAllowedRoot {
		return false
	}
	base := filepath.Base(sourceAbs)
	stem := strings.TrimSuffix(base, filepath.Ext(base))
	prompt := strings.ToLower(strings.ReplaceAll(input.Prompt, "\\ ", " "))
	if strings.Contains(prompt, strings.ToLower(base)) ||
		strings.Contains(prompt, strings.ToLower(stem)) {
		return true
	}
	tokens := localPDFSearchTokens(input.Prompt, "")
	return len(tokens) >= 2 && localPDFMatchScore(base, tokens) >= 50
}

func isRecentContextFile(input commandInput, sourceAbs string) bool {
	sourceAbs, _ = filepath.Abs(expandHome(sourceAbs))
	for _, item := range input.RecentContext {
		if item.Path == nil || *item.Path == "" {
			continue
		}
		if !strings.EqualFold(item.Kind, "file") {
			continue
		}
		itemPath, err := filepath.Abs(expandHome(*item.Path))
		if err != nil {
			continue
		}
		if sameExpandedPath(sourceAbs, itemPath) {
			return true
		}
	}
	return false
}

func explicitlyMentioned(prompt, path string) bool {
	if path == "" {
		return false
	}
	prompt = strings.ReplaceAll(prompt, "\\ ", " ")
	return strings.Contains(prompt, path)
}

func downloadFile(rawURL, output string) error {
	const maxDownloadBytes = 100 * 1024 * 1024
	if err := os.MkdirAll(filepath.Dir(output), 0o755); err != nil {
		return err
	}
	req, err := http.NewRequest("GET", rawURL, nil)
	if err != nil {
		return err
	}
	req.Header.Set("User-Agent", "AgentUsesComputer/0.1")
	resp, err := (&http.Client{Timeout: 90 * time.Second}).Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return fmt.Errorf("download failed with HTTP %d", resp.StatusCode)
	}
	contentType := strings.ToLower(resp.Header.Get("Content-Type"))
	if resp.ContentLength > maxDownloadBytes {
		return fmt.Errorf("download rejected: content length %d exceeds %d bytes", resp.ContentLength, maxDownloadBytes)
	}
	expectPDF := looksLikePDFPath(output) || strings.Contains(strings.ToLower(rawURL), ".pdf")
	if expectPDF && contentType != "" &&
		!strings.Contains(contentType, "pdf") &&
		!strings.Contains(contentType, "octet-stream") {
		return fmt.Errorf("download rejected: expected PDF content but got %q", resp.Header.Get("Content-Type"))
	}
	file, err := os.Create(output)
	if err != nil {
		return err
	}
	defer file.Close()
	written, err := io.Copy(file, io.LimitReader(resp.Body, maxDownloadBytes+1))
	if err != nil {
		return err
	}
	if written == 0 {
		return errors.New("download rejected: response body was empty")
	}
	if written > maxDownloadBytes {
		return fmt.Errorf("download rejected: response exceeded %d bytes", maxDownloadBytes)
	}
	if resp.ContentLength > 0 && written < resp.ContentLength {
		return fmt.Errorf("download rejected: truncated response wrote %d of %d bytes", written, resp.ContentLength)
	}
	if expectPDF {
		return verifyPDF(output)
	}
	return nil
}

func extractLinks(input commandInput, s step, state *executionState) ([]string, error) {
	rawURL := requiredString(s, "url")
	output := optionalString(s, "outputPath", "")
	filter := optionalString(s, "filter", "")
	if !isPreviousStepReference(rawURL) {
		if observation, err := runBrowserTool(input, "extractLinks", map[string]any{
			"url":    rawURL,
			"filter": filter,
		}); err == nil && len(observation.Links) > 0 {
			rememberBrowserObservation(state, observation)
			links := browserObservationURLs(observation)
			if filter != "" {
				links = filterLinksByHint(links, filter+" "+input.Prompt)
			}
			if len(links) > 0 {
				state.lastLinks = uniqueStrings(append(state.lastLinks, links...))
				stage := stageLabelForStep(s)
				emit("log", &stage, formatLinks(links), 0.58, nil)
				if output == "" {
					return nil, nil
				}
				if err := ensureManagedPath(input, output); err != nil {
					return nil, err
				}
				payload := map[string]any{"source": rawURL, "links": links, "observation": observation}
				if err := writeJSONFile(output, payload); err != nil {
					return nil, err
				}
				return []string{output}, verifyNonEmpty(output)
			}
		}
	}
	sources, err := linkExtractionSources(rawURL, state)
	if err != nil {
		return nil, err
	}
	var links []string
	var failures []string
	for _, source := range sources {
		if isLikelyPDFURL(source, filter+" "+input.Prompt) {
			links = append(links, source)
			continue
		}
		resp, err := (&http.Client{Timeout: 30 * time.Second}).Get(source)
		if err != nil {
			failures = append(failures, fmt.Sprintf("%s: %v", source, err))
			continue
		}
		data, _ := io.ReadAll(io.LimitReader(resp.Body, 2_000_000))
		statusCode := resp.StatusCode
		resp.Body.Close()
		if statusCode < 200 || statusCode >= 300 {
			failures = append(failures, fmt.Sprintf("%s: HTTP %d", source, statusCode))
			continue
		}
		links = append(links, linksFromHTML(string(data), source, filter)...)
	}
	links = uniqueStrings(links)
	if len(links) == 0 {
		if len(failures) > 0 {
			return nil, fmt.Errorf("link extraction found no links; %s", strings.Join(failures, "; "))
		}
		return nil, errors.New("link extraction found no links")
	}
	state.lastLinks = links
	stage := stageLabelForStep(s)
	emit("log", &stage, formatLinks(links), 0.58, nil)
	if output == "" {
		return nil, nil
	}
	if err := ensureManagedPath(input, output); err != nil {
		return nil, err
	}
	if err := os.MkdirAll(filepath.Dir(output), 0o755); err != nil {
		return nil, err
	}
	payload, err := json.MarshalIndent(map[string]any{"source": rawURL, "links": links}, "", "  ")
	if err != nil {
		return nil, err
	}
	if err := os.WriteFile(output, payload, 0o644); err != nil {
		return nil, err
	}
	return []string{output}, verifyNonEmpty(output)
}

func runBrowserTool(input commandInput, action string, args map[string]any) (*browserObservation, error) {
	sidecar := getenv("AUC_BROWSER_SIDECAR", defaultBrowserSidecarPath())
	if sidecar == "" {
		return nil, errors.New("browser sidecar path is empty")
	}
	payload := map[string]any{
		"action":        action,
		"args":          args,
		"outputRoot":    input.OutputRoot,
		"workspaceRoot": input.WorkspaceRoot,
	}
	data, err := json.Marshal(payload)
	if err != nil {
		return nil, err
	}
	cmd := exec.Command("node", sidecar)
	cmd.Stdin = bytes.NewReader(data)
	output, err := cmd.CombinedOutput()
	if err != nil {
		return nil, fmt.Errorf("browser sidecar %s failed: %w: %s", action, err, strings.TrimSpace(string(output)))
	}
	var observation browserObservation
	if err := json.Unmarshal(output, &observation); err != nil {
		return nil, fmt.Errorf("browser sidecar returned invalid observation: %w: %s", err, strings.TrimSpace(string(output)))
	}
	if observation.Error != "" {
		return &observation, errors.New(observation.Error)
	}
	if observation.Action == "" {
		observation.Action = action
	}
	return &observation, nil
}

func defaultBrowserSidecarPath() string {
	wd, err := os.Getwd()
	if err != nil {
		return ""
	}
	return filepath.Join(filepath.Dir(wd), "browser-sidecar", "browser-agent.mjs")
}

func rememberBrowserObservation(state *executionState, observation *browserObservation) {
	if state == nil || observation == nil {
		return
	}
	state.lastBrowser = observation
	if observation.URL != "" {
		state.currentURL = observation.URL
	}
	state.lastLinks = uniqueStrings(append(state.lastLinks, browserObservationURLs(observation)...))
	if len(observation.Downloads) > 0 {
		state.lastLocalFile = observation.Downloads[len(observation.Downloads)-1]
	}
}

func browserObservationURLs(observation *browserObservation) []string {
	if observation == nil {
		return nil
	}
	var urls []string
	for _, link := range observation.Links {
		if link.URL != "" {
			urls = append(urls, link.URL)
		}
	}
	return uniqueStrings(urls)
}

func browserObservationArtifacts(observation *browserObservation) []string {
	if observation == nil {
		return nil
	}
	var artifacts []string
	if observation.ScreenshotPath != "" {
		artifacts = append(artifacts, observation.ScreenshotPath)
	}
	artifacts = append(artifacts, observation.Downloads...)
	return uniqueStrings(artifacts)
}

func emitBrowserObservation(stageName string, observation *browserObservation, progress float64) {
	if observation == nil {
		return
	}
	stage := stageName
	parts := []string{}
	if observation.Title != "" {
		parts = append(parts, observation.Title)
	}
	if observation.URL != "" {
		parts = append(parts, observation.URL)
	}
	if len(observation.Links) > 0 {
		parts = append(parts, fmt.Sprintf("%d links", len(observation.Links)))
	}
	if len(observation.Buttons) > 0 {
		parts = append(parts, fmt.Sprintf("%d buttons", len(observation.Buttons)))
	}
	message := strings.Join(parts, " · ")
	if message == "" {
		message = "Browser observation captured."
	}
	artifacts := browserObservationArtifacts(observation)
	emit("log", &stage, message, progress, artifacts)
	if observation.URL != "" || observation.Title != "" {
		path := ""
		if observation.ScreenshotPath != "" {
			path = observation.ScreenshotPath
		}
		emitContext(&stage, "Remembered browser observation: "+firstNonEmpty(observation.Title, observation.URL), progress, artifacts, newContextItem("browserObservation", firstNonEmpty(observation.Title, observation.URL), observation.URL, path, "browser "+stageName, 0.9, []string{"open", "download", "screenshot"}))
	}
}

func filterLinksByHint(links []string, hint string) []string {
	var filtered []string
	for _, link := range links {
		if isLikelyPDFURL(link, hint) || strings.TrimSpace(hint) == "" {
			filtered = append(filtered, link)
		}
	}
	if len(filtered) == 0 {
		return links
	}
	return uniqueStrings(filtered)
}

func linkExtractionSources(rawURL string, state *executionState) ([]string, error) {
	rawURL = strings.TrimSpace(rawURL)
	if isPreviousStepReference(rawURL) {
		if state != nil && state.lastSearchResult != nil && len(state.lastSearchResult.Items) > 0 {
			return searchResultURLs(state.lastSearchResult), nil
		}
		return nil, errors.New("browser.extractLinks referenced previous search results, but no search results are available")
	}
	parsed, err := url.Parse(rawURL)
	if err != nil || parsed.Scheme == "" {
		return nil, fmt.Errorf("browser.extractLinks.url must be a URL or previous search reference, got %q", rawURL)
	}
	return []string{rawURL}, nil
}

func resolveDownloadURL(input commandInput, s step, state *executionState) (string, error) {
	rawURL := optionalString(s, "url", "")
	hint := strings.Join([]string{input.Prompt, optionalString(s, "filter", ""), optionalString(s, "expectedContentType", "")}, " ")
	if rawURL != "" && !isPreviousStepReference(rawURL) {
		parsed, err := url.Parse(rawURL)
		if err == nil && parsed.Scheme != "" {
			return rawURL, nil
		}
	}
	var candidates []string
	if state != nil {
		candidates = append(candidates, state.lastLinks...)
		candidates = append(candidates, searchResultURLs(state.lastSearchResult)...)
	}
	selected := selectBestDownloadURL(candidates, hint, nil)
	if selected == "" {
		if rawURL == "" {
			return "", errors.New("web.download.url is required and no previous browser result could be used")
		}
		return "", fmt.Errorf("web.download.url must be a URL or previous result reference, got %q", rawURL)
	}
	stage := stageLabelForStep(s)
	emit("log", &stage, "Resolved download URL from previous browser results: "+selected, 0.62, nil)
	return selected, nil
}

func searchResultURLs(result *webSearchResult) []string {
	if result == nil {
		return nil
	}
	urls := make([]string, 0, len(result.Items))
	for _, item := range result.Items {
		if item.URL != "" {
			urls = append(urls, item.URL)
		}
	}
	return uniqueStrings(urls)
}

func extractSearchResultPDFLinks(input commandInput, result *webSearchResult) []string {
	if result == nil {
		return nil
	}
	sources := searchResultURLs(result)
	var links []string
	for i, source := range sources {
		if i >= 4 {
			break
		}
		if isLikelyPDFURL(source, input.Prompt+" pdf") {
			links = append(links, source)
			continue
		}
		resp, err := (&http.Client{Timeout: 15 * time.Second}).Get(source)
		if err != nil {
			continue
		}
		data, _ := io.ReadAll(io.LimitReader(resp.Body, 1_000_000))
		statusCode := resp.StatusCode
		resp.Body.Close()
		if statusCode < 200 || statusCode >= 300 {
			continue
		}
		body := string(data)
		links = append(links, arxivPDFURLsFromText(body)...)
		links = append(links, linksFromHTML(body, source, "pdf")...)
	}
	return uniqueStrings(links)
}

func arxivPDFURLsFromText(text string) []string {
	var urls []string
	add := func(id string) {
		id = strings.TrimSpace(id)
		id = regexp.MustCompile(`(?i)v\d+$`).ReplaceAllString(id, "")
		if id == "" {
			return
		}
		urls = append(urls, "https://arxiv.org/pdf/"+id)
	}
	for _, match := range regexp.MustCompile(`(?i)arxiv[:/ ]+(\d{4}\.\d{4,5})(?:v\d+)?`).FindAllStringSubmatch(text, -1) {
		if len(match) > 1 {
			add(match[1])
		}
	}
	for _, match := range regexp.MustCompile(`(?i)arxiv\.org/(?:abs|pdf)/(\d{4}\.\d{4,5})(?:v\d+)?`).FindAllStringSubmatch(text, -1) {
		if len(match) > 1 {
			add(match[1])
		}
	}
	return uniqueStrings(urls)
}

func isPreviousStepReference(value string) bool {
	lower := strings.ToLower(strings.TrimSpace(value))
	if lower == "" {
		return true
	}
	return strings.Contains(lower, "previous") ||
		strings.Contains(lower, "prior") ||
		strings.Contains(lower, "last step") ||
		strings.Contains(lower, "search result") ||
		strings.Contains(lower, "extracted link") ||
		strings.Contains(lower, "first result") ||
		strings.Contains(lower, "best result")
}

func selectBestDownloadURL(candidates []string, hint string, skip map[string]bool) string {
	bestURL := ""
	bestScore := 0
	seen := map[string]bool{}
	for _, candidate := range candidates {
		candidate = strings.TrimSpace(candidate)
		if candidate == "" || seen[candidate] || skip[candidate] {
			continue
		}
		seen[candidate] = true
		parsed, err := url.Parse(candidate)
		if err != nil || parsed.Scheme == "" {
			continue
		}
		score := downloadURLScore(candidate, hint)
		if score > bestScore {
			bestScore = score
			bestURL = candidate
		}
	}
	return bestURL
}

func downloadURLScore(candidate, hint string) int {
	lower := strings.ToLower(candidate)
	score := 1
	if isLikelyPDFURL(candidate, hint) {
		score += 100
	}
	if strings.Contains(lower, "arxiv.org/pdf") || strings.Contains(lower, "/pdf/") {
		score += 40
	}
	if strings.Contains(lower, "paper") {
		score += 10
	}
	for _, token := range significantTokens(hint) {
		if strings.Contains(lower, token) {
			score += 3
		}
	}
	return score
}

func isLikelyPDFURL(candidate, hint string) bool {
	lower := strings.ToLower(candidate)
	hint = strings.ToLower(hint)
	return strings.HasSuffix(strings.Split(lower, "?")[0], ".pdf") ||
		strings.Contains(lower, "/pdf/") ||
		strings.Contains(lower, "format=pdf") ||
		(strings.Contains(hint, "pdf") && strings.Contains(lower, "pdf"))
}

func significantTokens(text string) []string {
	tokenRE := regexp.MustCompile(`[a-zA-Z0-9]{4,}`)
	var tokens []string
	for _, token := range tokenRE.FindAllString(strings.ToLower(text), -1) {
		switch token {
		case "https", "http", "paper", "download", "search", "with", "from", "that", "this", "link", "result":
			continue
		}
		tokens = append(tokens, token)
	}
	return uniqueStrings(tokens)
}

func minInt(a, b int) int {
	if a < b {
		return a
	}
	return b
}

func formatLinks(links []string) string {
	if len(links) == 0 {
		return "No links extracted."
	}
	var builder strings.Builder
	builder.WriteString("Extracted links:\n")
	for i, link := range links {
		if i >= 5 {
			break
		}
		builder.WriteString(fmt.Sprintf("%d. %s\n", i+1, link))
	}
	return strings.TrimSpace(builder.String())
}

func searchWebWithBrowser(input commandInput, query string) (*webSearchResult, *browserObservation, error) {
	observation, err := runBrowserTool(input, "search", map[string]any{"query": query})
	if err == nil && observation != nil && len(observation.Links) > 0 {
		items := make([]webSearchItem, 0, len(observation.Links))
		for _, link := range observation.Links {
			if link.URL == "" {
				continue
			}
			items = append(items, webSearchItem{
				Title:   firstNonEmpty(link.Text, link.URL),
				URL:     link.URL,
				Snippet: strings.TrimSpace(observation.Text),
			})
			if len(items) >= 10 {
				break
			}
		}
		if len(items) > 0 {
			return &webSearchResult{Query: query, Items: items}, observation, nil
		}
	}
	result, httpErr := searchWeb(query)
	if httpErr != nil {
		if err != nil {
			return nil, observation, fmt.Errorf("rendered search failed (%v); HTTP fallback failed: %w", err, httpErr)
		}
		return nil, observation, httpErr
	}
	return result, observation, nil
}

func searchWeb(query string) (*webSearchResult, error) {
	query = strings.TrimSpace(query)
	if query == "" {
		return nil, errors.New("browser.search query is required")
	}
	req, err := http.NewRequest("GET", "https://duckduckgo.com/html/?q="+url.QueryEscape(query), nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", "AgentUsesComputer/0.1")
	resp, err := (&http.Client{Timeout: 30 * time.Second}).Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return nil, fmt.Errorf("search failed with HTTP %d", resp.StatusCode)
	}
	data, _ := io.ReadAll(io.LimitReader(resp.Body, 2_000_000))
	result := parseDuckDuckGoResults(query, string(data))
	if len(result.Items) == 0 {
		return nil, errors.New("search returned no parseable results")
	}
	return result, nil
}

func parseDuckDuckGoResults(query, body string) *webSearchResult {
	result := &webSearchResult{Query: query, Items: []webSearchItem{}}
	blockRE := regexp.MustCompile(`(?s)<div[^>]+class="result[^"]*"[^>]*>(.*?)</div>\s*</div>`)
	titleRE := regexp.MustCompile(`(?s)<a[^>]+class="result__a"[^>]+href="([^"]+)"[^>]*>(.*?)</a>`)
	snippetRE := regexp.MustCompile(`(?s)<a[^>]+class="result__snippet"[^>]*>(.*?)</a>|<div[^>]+class="result__snippet"[^>]*>(.*?)</div>`)
	blocks := blockRE.FindAllStringSubmatch(body, 12)
	for _, block := range blocks {
		titleMatch := titleRE.FindStringSubmatch(block[1])
		if len(titleMatch) < 3 {
			continue
		}
		rawURL := html.UnescapeString(titleMatch[1])
		cleanURL := cleanSearchURL(rawURL)
		title := cleanHTMLText(titleMatch[2])
		snippet := ""
		if snippetMatch := snippetRE.FindStringSubmatch(block[1]); len(snippetMatch) > 0 {
			for _, candidate := range snippetMatch[1:] {
				if strings.TrimSpace(candidate) != "" {
					snippet = cleanHTMLText(candidate)
					break
				}
			}
		}
		if cleanURL != "" && title != "" {
			result.Items = append(result.Items, webSearchItem{Title: title, URL: cleanURL, Snippet: snippet})
		}
	}
	return result
}

func cleanSearchURL(raw string) string {
	parsed, err := url.Parse(raw)
	if err == nil && strings.Contains(parsed.Path, "/l/") {
		if uddg := parsed.Query().Get("uddg"); uddg != "" {
			return uddg
		}
	}
	return raw
}

func cleanHTMLText(value string) string {
	tagRE := regexp.MustCompile(`<[^>]+>`)
	value = tagRE.ReplaceAllString(value, " ")
	value = html.UnescapeString(value)
	return strings.Join(strings.Fields(value), " ")
}

func formatSearchResult(result *webSearchResult) string {
	if result == nil || len(result.Items) == 0 {
		return "No search results captured."
	}
	var builder strings.Builder
	builder.WriteString("Search results for ")
	builder.WriteString(result.Query)
	builder.WriteString(":\n")
	for i, item := range result.Items {
		if i >= 5 {
			break
		}
		builder.WriteString(fmt.Sprintf("%d. %s - %s\n", i+1, item.Title, item.URL))
	}
	return strings.TrimSpace(builder.String())
}

func synthesizeMarkdown(prompt, query string, result *webSearchResult) (string, error) {
	if fake := os.Getenv("AUC_MARKDOWN_FAKE_RESPONSE"); fake != "" {
		data, err := os.ReadFile(fake)
		return string(data), err
	}
	if result == nil || len(result.Items) == 0 {
		return "", errors.New("artifact.writeMarkdown needs body, prior browser.search results, or prior document.queryPdfText results")
	}
	apiKey := os.Getenv("OPENAI_API_KEY")
	if apiKey == "" {
		return "", errors.New("OPENAI_API_KEY is required to synthesize markdown from search results")
	}
	model := getenv("OPENAI_MODEL", defaultModel)
	reasoningEffort := markdownReasoningEffort()
	system := `Turn search results into concise Markdown that directly satisfies the user's request. Use only the supplied search results as sources. Include links. Do not invent businesses, prices, addresses, or rankings beyond the provided snippets.`
	inputText := map[string]any{
		"prompt":        prompt,
		"query":         query,
		"searchResults": result.Items,
	}
	payload, _ := json.Marshal(inputText)
	body := map[string]any{
		"model": model,
		"input": []map[string]any{
			{"role": "system", "content": []map[string]string{{"type": "input_text", "text": system}}},
			{"role": "user", "content": []map[string]string{{"type": "input_text", "text": string(payload)}}},
		},
	}
	addReasoning(body, reasoningEffort)
	logf("requesting OpenAI markdown synthesis model=%q reasoning=%q", model, reasoningEffort)
	data, err := json.Marshal(body)
	if err != nil {
		return "", err
	}
	req, err := http.NewRequest("POST", "https://api.openai.com/v1/responses", bytes.NewReader(data))
	if err != nil {
		return "", err
	}
	req.Header.Set("Authorization", "Bearer "+apiKey)
	req.Header.Set("Content-Type", "application/json")
	resp, err := (&http.Client{Timeout: 90 * time.Second}).Do(req)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	respData, _ := io.ReadAll(resp.Body)
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return "", fmt.Errorf("markdown synthesis failed with HTTP %d: %s", resp.StatusCode, string(respData))
	}
	text, err := responseOutputText(respData)
	if err != nil {
		return "", err
	}
	text = strings.TrimSpace(text)
	if text == "" {
		return "", errors.New("markdown synthesis returned empty text")
	}
	return text, nil
}

func markdownFromPDFQueryResult(result *pdfQueryResult) string {
	result = normalizePDFQueryResult(result)
	var b strings.Builder
	b.WriteString("# PDF Query Result\n\n")
	b.WriteString("## Answer\n\n")
	b.WriteString(result.Answer)
	b.WriteString("\n")
	if result.Confidence > 0 {
		b.WriteString(fmt.Sprintf("\nConfidence: %.0f%%\n", result.Confidence*100))
	}
	if len(result.Totals) > 0 {
		b.WriteString("\n## Totals\n\n")
		for _, total := range result.Totals {
			b.WriteString("- ")
			b.WriteString(total.Label)
			if strings.TrimSpace(total.Value) != "" {
				b.WriteString(": ")
				b.WriteString(total.Value)
			}
			b.WriteString("\n")
		}
	}
	if len(result.Records) > 0 {
		b.WriteString("\n## Transactions\n\n")
		b.WriteString("| Date | Description | Vendor | Txn ID | Debit | Credit | Balance | Page |\n")
		b.WriteString("| --- | --- | --- | --- | --- | --- | --- | --- |\n")
		for _, record := range result.Records {
			b.WriteString("| ")
			b.WriteString(markdownTableCell(record.Date))
			b.WriteString(" | ")
			b.WriteString(markdownTableCell(firstNonEmpty(record.Description, record.RawText)))
			b.WriteString(" | ")
			b.WriteString(markdownTableCell(record.Vendor))
			b.WriteString(" | ")
			b.WriteString(markdownTableCell(record.TxnID))
			b.WriteString(" | ")
			b.WriteString(markdownTableCell(record.Debit))
			b.WriteString(" | ")
			b.WriteString(markdownTableCell(record.Credit))
			b.WriteString(" | ")
			b.WriteString(markdownTableCell(record.Balance))
			b.WriteString(" | ")
			if record.Page > 0 {
				b.WriteString(strconv.Itoa(record.Page))
			}
			b.WriteString(" |\n")
		}
	}
	if len(result.Notes) > 0 {
		b.WriteString("\n## Notes\n\n")
		for _, note := range result.Notes {
			b.WriteString("- ")
			b.WriteString(note)
			b.WriteString("\n")
		}
	}
	return strings.TrimSpace(b.String()) + "\n"
}

func markdownTableCell(value string) string {
	value = strings.TrimSpace(strings.ReplaceAll(value, "\n", " "))
	value = strings.ReplaceAll(value, "|", "\\|")
	if value == "" {
		return " "
	}
	return value
}

func firstNonEmpty(values ...string) string {
	for _, value := range values {
		if strings.TrimSpace(value) != "" {
			return value
		}
	}
	return ""
}

func firstNonEmptyFromSlices(groups ...[]string) string {
	for _, group := range groups {
		for _, value := range group {
			if strings.TrimSpace(value) != "" {
				return value
			}
		}
	}
	return ""
}

func writeMarkdownFile(output, body string) error {
	if err := os.MkdirAll(filepath.Dir(output), 0o755); err != nil {
		return err
	}
	body = strings.TrimSpace(body)
	if body == "" {
		return errors.New("markdown body is empty")
	}
	return os.WriteFile(output, []byte(body+"\n"), 0o644)
}

func linksFromHTML(html, baseURL, filter string) []string {
	var links []string
	seen := map[string]bool{}
	lower := strings.ToLower(html)
	filter = strings.ToLower(filter)
	for offset := 0; ; {
		index := strings.Index(lower[offset:], "href=")
		if index < 0 {
			break
		}
		start := offset + index + len("href=")
		if start >= len(html) {
			break
		}
		quote := html[start]
		if quote != '"' && quote != '\'' {
			offset = start
			continue
		}
		end := strings.IndexByte(html[start+1:], quote)
		if end < 0 {
			break
		}
		raw := html[start+1 : start+1+end]
		resolved := resolveURL(baseURL, raw)
		if resolved != "" && linkMatchesFilter(resolved, filter) && !seen[resolved] {
			seen[resolved] = true
			links = append(links, resolved)
		}
		offset = start + 1 + end
	}
	return links
}

func linkMatchesFilter(candidate, filter string) bool {
	filter = strings.TrimSpace(strings.ToLower(filter))
	if filter == "" {
		return true
	}
	lower := strings.ToLower(candidate)
	if strings.Contains(lower, filter) {
		return true
	}
	if strings.Contains(filter, "pdf") && isLikelyPDFURL(candidate, filter) {
		return true
	}
	matches := 0
	for _, token := range significantTokens(filter) {
		if strings.Contains(lower, token) {
			matches++
		}
	}
	return matches >= 2
}

func resolveURL(baseURL, raw string) string {
	parsed, err := url.Parse(strings.TrimSpace(raw))
	if err != nil || parsed.Scheme == "javascript" || parsed.Scheme == "mailto" {
		return ""
	}
	base, err := url.Parse(baseURL)
	if err != nil {
		return parsed.String()
	}
	return base.ResolveReference(parsed).String()
}

func extractPDFText(inputPDF, outputPath string) error {
	if err := verifyPDF(inputPDF); err != nil {
		return err
	}
	if encrypted, err := pdfIsEncrypted(inputPDF); err != nil {
		return err
	} else if encrypted {
		return errors.New("encrypted PDFs are not supported for text extraction")
	}
	pdftotext, err := findExecutable("pdftotext", "/opt/homebrew/bin/pdftotext", "/usr/local/bin/pdftotext")
	if err != nil {
		return errors.New("pdftotext is required for document.extractPdfText")
	}
	output, err := runCommandOutput(pdftotext, "-layout", inputPDF, "-")
	if err != nil {
		return err
	}
	pages := splitPDFTextPages(output)
	if len(pages) == 0 {
		return errors.New("PDF text extraction returned no text; OCR may be required")
	}
	doc := pdfTextDocument{SourcePath: inputPDF, Pages: pages}
	return writeJSONFile(outputPath, doc)
}

func pdfIsEncrypted(inputPDF string) (bool, error) {
	pdfinfo, err := findExecutable("pdfinfo", "/opt/homebrew/bin/pdfinfo", "/usr/local/bin/pdfinfo")
	if err != nil {
		return false, nil
	}
	output, err := runCommandOutput(pdfinfo, inputPDF)
	if err != nil {
		return false, err
	}
	for _, line := range strings.Split(output, "\n") {
		if strings.HasPrefix(strings.ToLower(strings.TrimSpace(line)), "encrypted:") {
			return strings.Contains(strings.ToLower(line), "yes"), nil
		}
	}
	return false, nil
}

func splitPDFTextPages(text string) []pdfTextPage {
	parts := strings.Split(text, "\f")
	pages := make([]pdfTextPage, 0, len(parts))
	for i, part := range parts {
		cleaned := strings.TrimSpace(part)
		if cleaned == "" {
			continue
		}
		pages = append(pages, pdfTextPage{Page: i + 1, Text: cleaned})
	}
	return pages
}

func ensurePDFTextInput(input commandInput, path string) (string, []string, error) {
	if !looksLikePDFPath(path) {
		return path, nil, nil
	}
	if err := ensureReadablePath(input, path); err != nil {
		return "", nil, err
	}
	if err := verifyPDF(path); err != nil {
		return "", nil, err
	}
	output := defaultSiblingOutput(input, path, "extracted_pdf_text.json", ".pdftext.json")
	if err := ensureManagedPath(input, output); err != nil {
		return "", nil, err
	}
	if err := extractPDFText(path, output); err != nil {
		return "", nil, err
	}
	if err := verifyNonEmpty(output); err != nil {
		return "", nil, err
	}
	return output, []string{output}, nil
}

func inspectFile(path string) (*fileInspection, error) {
	clean, err := filepath.Abs(expandHome(path))
	if err != nil {
		return nil, err
	}
	info, err := os.Stat(clean)
	if err != nil {
		return nil, err
	}
	if info.IsDir() {
		return nil, fmt.Errorf("expected a file, got directory: %s", path)
	}
	ext := strings.ToLower(filepath.Ext(clean))
	kind := kindForExtension(ext)
	strategy := extractionStrategyForExtension(ext)
	if strategy == "unsupported" && looksLikePDFPath(clean) {
		kind = "pdf"
		strategy = "pdf_text"
	}
	return &fileInspection{
		Path:               clean,
		Name:               filepath.Base(clean),
		Extension:          ext,
		Kind:               kind,
		Size:               info.Size(),
		ModifiedAt:         info.ModTime(),
		Readable:           true,
		ExtractionStrategy: strategy,
	}, nil
}

func kindForExtension(ext string) string {
	switch strings.ToLower(ext) {
	case ".pdf":
		return "pdf"
	case ".csv":
		return "csv"
	case ".json":
		return "json"
	case ".txt", ".md", ".markdown", ".log":
		return "text"
	case ".html", ".htm":
		return "html"
	case ".docx":
		return "docx"
	case ".png", ".jpg", ".jpeg", ".gif", ".heic", ".tif", ".tiff":
		return "image"
	default:
		return "unknown"
	}
}

func extractionStrategyForExtension(ext string) string {
	switch strings.ToLower(ext) {
	case ".pdf":
		return "pdf_text"
	case ".csv", ".json", ".txt", ".md", ".markdown", ".log":
		return "plain_text"
	case ".html", ".htm":
		return "html_text"
	case ".docx":
		return "docx_text"
	default:
		return "unsupported"
	}
}

func extractGenericText(inputPath, outputPath string) error {
	inspection, err := inspectFile(inputPath)
	if err != nil {
		return err
	}
	switch inspection.ExtractionStrategy {
	case "pdf_text":
		if err := extractPDFText(inputPath, outputPath); err != nil {
			return err
		}
		return normalizePDFTextArtifactToGeneric(outputPath, inputPath)
	case "plain_text":
		data, err := os.ReadFile(expandHome(inputPath))
		if err != nil {
			return err
		}
		if !looksTextLike(data) {
			return fmt.Errorf("file does not look text-readable: %s", inputPath)
		}
		doc := textDocument{SourcePath: inputPath, Kind: inspection.Kind, Text: string(data)}
		return writeJSONFile(outputPath, doc)
	case "html_text":
		data, err := os.ReadFile(expandHome(inputPath))
		if err != nil {
			return err
		}
		doc := textDocument{SourcePath: inputPath, Kind: "html", Text: cleanHTMLText(string(data))}
		return writeJSONFile(outputPath, doc)
	case "docx_text":
		text, err := extractDocxText(inputPath)
		if err != nil {
			return err
		}
		doc := textDocument{SourcePath: inputPath, Kind: "docx", Text: text}
		return writeJSONFile(outputPath, doc)
	default:
		return fmt.Errorf("unsupported extraction strategy for %s file: %s", inspection.Kind, inputPath)
	}
}

func normalizePDFTextArtifactToGeneric(path, source string) error {
	data, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	var pdfDoc pdfTextDocument
	if err := json.Unmarshal(data, &pdfDoc); err != nil {
		return err
	}
	doc := textDocument{SourcePath: source, Kind: "pdf"}
	for _, page := range pdfDoc.Pages {
		doc.Pages = append(doc.Pages, textPage{Page: page.Page, Text: page.Text})
		if doc.Text != "" {
			doc.Text += "\n\n"
		}
		doc.Text += page.Text
	}
	return writeJSONFile(path, doc)
}

func extractDocxText(path string) (string, error) {
	textutil, err := findExecutable("textutil", "/usr/bin/textutil")
	if err != nil {
		return "", errors.New("textutil is required for DOCX text extraction")
	}
	return runCommandOutput(textutil, "-convert", "txt", "-stdout", expandHome(path))
}

func looksTextLike(data []byte) bool {
	if len(data) == 0 {
		return true
	}
	sample := data
	if len(sample) > 4096 {
		sample = sample[:4096]
	}
	zeros := 0
	for _, b := range sample {
		if b == 0 {
			zeros++
		}
	}
	return zeros == 0
}

func looksLikePDFPath(path string) bool {
	if strings.EqualFold(filepath.Ext(path), ".pdf") {
		return true
	}
	data, err := os.ReadFile(path)
	return err == nil && bytes.HasPrefix(data, []byte("%PDF"))
}

func queryPDFText(textPath, query string) (*pdfQueryResult, error) {
	if fake := os.Getenv("AUC_PDF_QUERY_FAKE_RESPONSE"); fake != "" {
		data, err := os.ReadFile(fake)
		if err != nil {
			return nil, err
		}
		var result pdfQueryResult
		if err := json.Unmarshal(data, &result); err != nil {
			return nil, err
		}
		return normalizePDFQueryResult(&result), nil
	}
	data, err := os.ReadFile(textPath)
	if err != nil {
		return nil, err
	}
	var doc pdfTextDocument
	if err := json.Unmarshal(data, &doc); err != nil {
		return nil, err
	}
	if len(doc.Pages) == 0 {
		return nil, errors.New("extracted PDF text has no pages")
	}
	apiKey := os.Getenv("OPENAI_API_KEY")
	if apiKey == "" {
		return nil, errors.New("OPENAI_API_KEY is required for document.queryPdfText")
	}
	model := getenv("OPENAI_MODEL", defaultModel)
	reasoningEffort := pdfQueryReasoningEffort(query)
	body := map[string]any{
		"model": model,
		"input": []map[string]any{
			{
				"role": "system",
				"content": []map[string]string{{
					"type": "input_text",
					"text": "Answer user queries against extracted PDF text. Return only facts supported by the supplied pages. Lead with a concise, useful answer in plain language. Keep the answer to 2-5 short sentences or bullets unless the user asks for exhaustive output. Include brief source/page evidence when available. Do not mention schemas, tools, confidence scores, or internal extraction files. For transaction-like rows, fill date, description, vendor, txn_id, debit, credit, balance when present; otherwise leave fields empty.",
				}},
			},
			{
				"role": "user",
				"content": []map[string]string{{
					"type": "input_text",
					"text": "Query: " + query + "\n\nExtracted PDF JSON:\n" + string(data),
				}},
			},
		},
		"text": map[string]any{
			"format": map[string]any{
				"type":   "json_schema",
				"name":   "auc_pdf_query_result",
				"strict": true,
				"schema": pdfQueryResponseSchema(),
			},
		},
	}
	addReasoning(body, reasoningEffort)
	logf("requesting OpenAI PDF query model=%q reasoning=%q", model, reasoningEffort)
	requestData, err := json.Marshal(body)
	if err != nil {
		return nil, err
	}
	req, err := http.NewRequest("POST", "https://api.openai.com/v1/responses", bytes.NewReader(requestData))
	if err != nil {
		return nil, err
	}
	req.Header.Set("Authorization", "Bearer "+apiKey)
	req.Header.Set("Content-Type", "application/json")
	resp, err := (&http.Client{Timeout: 90 * time.Second}).Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	respData, _ := io.ReadAll(resp.Body)
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return nil, fmt.Errorf("PDF query request failed with HTTP %d: %s", resp.StatusCode, string(respData))
	}
	text, err := responseOutputText(respData)
	if err != nil {
		return nil, err
	}
	var result pdfQueryResult
	if err := json.Unmarshal([]byte(text), &result); err != nil {
		return nil, err
	}
	return normalizePDFQueryResult(&result), nil
}

func pdfQueryResponseSchema() map[string]any {
	recordProps := map[string]any{
		"date":        map[string]any{"type": "string"},
		"description": map[string]any{"type": "string"},
		"vendor":      map[string]any{"type": "string"},
		"txn_id":      map[string]any{"type": "string"},
		"debit":       map[string]any{"type": "string"},
		"credit":      map[string]any{"type": "string"},
		"balance":     map[string]any{"type": "string"},
		"page":        map[string]any{"type": "integer"},
		"raw_text":    map[string]any{"type": "string"},
	}
	return map[string]any{
		"type":                 "object",
		"additionalProperties": false,
		"required":             []string{"answer", "records", "totals", "confidence", "notes"},
		"properties": map[string]any{
			"answer":     map[string]any{"type": "string"},
			"confidence": map[string]any{"type": "number"},
			"notes":      map[string]any{"type": "array", "items": map[string]any{"type": "string"}},
			"totals": map[string]any{
				"type": "array",
				"items": map[string]any{
					"type":                 "object",
					"additionalProperties": false,
					"required":             []string{"label", "value"},
					"properties": map[string]any{
						"label": map[string]any{"type": "string"},
						"value": map[string]any{"type": "string"},
					},
				},
			},
			"records": map[string]any{
				"type": "array",
				"items": map[string]any{
					"type":                 "object",
					"additionalProperties": false,
					"required":             []string{"date", "description", "vendor", "txn_id", "debit", "credit", "balance", "page", "raw_text"},
					"properties":           recordProps,
				},
			},
		},
	}
}

func tableResultSchema() map[string]any {
	return map[string]any{
		"type":                 "object",
		"additionalProperties": false,
		"required":             []string{"summary", "columns", "rows", "confidence", "notes"},
		"properties": map[string]any{
			"summary":    map[string]any{"type": "string"},
			"columns":    map[string]any{"type": "array", "items": map[string]any{"type": "string"}},
			"confidence": map[string]any{"type": "number"},
			"notes":      map[string]any{"type": "array", "items": map[string]any{"type": "string"}},
			"rows": map[string]any{
				"type": "array",
				"items": map[string]any{
					"type":                 "object",
					"additionalProperties": map[string]any{"type": "string"},
				},
			},
		},
	}
}

func normalizePDFQueryResult(result *pdfQueryResult) *pdfQueryResult {
	if result.Answer == "" {
		result.Answer = "No supported answer was returned."
	}
	if result.Records == nil {
		result.Records = []pdfQueryRecord{}
	}
	if result.Totals == nil {
		result.Totals = []pdfQueryTotal{}
	}
	if result.Notes == nil {
		result.Notes = []string{}
	}
	if result.Confidence < 0 {
		result.Confidence = 0
	}
	if result.Confidence > 1 {
		result.Confidence = 1
	}
	return result
}

func formatPDFQueryResult(result *pdfQueryResult) string {
	return formatConcisePDFAnswer(result)
}

func formatConcisePDFAnswer(result *pdfQueryResult) string {
	result = normalizePDFQueryResult(result)
	var b strings.Builder
	b.WriteString(result.Answer)
	if len(result.Totals) > 0 {
		b.WriteString("\nTotals:")
		for i, total := range result.Totals {
			if i >= 4 {
				b.WriteString(fmt.Sprintf("\n- %d more totals in details", len(result.Totals)-i))
				break
			}
			b.WriteString("\n- " + total.Label + ": " + total.Value)
		}
	}
	if len(result.Records) > 0 {
		b.WriteString("\nMatched rows:")
		for i, record := range result.Records {
			if i >= 4 {
				b.WriteString(fmt.Sprintf("\n- %d more rows in details", len(result.Records)-i))
				break
			}
			b.WriteString("\n- " + recordSummary(record))
		}
	}
	if len(result.Notes) > 0 {
		b.WriteString("\nNotes:")
		for i, note := range result.Notes {
			if i >= 2 {
				break
			}
			b.WriteString("\n- " + note)
		}
	}
	return b.String()
}

func formatConciseTableAnswer(result *tableResult) string {
	result = normalizeTableResult(result)
	if strings.TrimSpace(result.Summary) != "" {
		return result.Summary
	}
	if len(result.Rows) == 0 {
		return "I did not find structured rows for that request."
	}
	return fmt.Sprintf("Found %d row%s with %d column%s.", len(result.Rows), pluralSuffix(len(result.Rows)), len(result.Columns), pluralSuffix(len(result.Columns)))
}

func pluralSuffix(n int) string {
	if n == 1 {
		return ""
	}
	return "s"
}

func recordSummary(record pdfQueryRecord) string {
	parts := []string{}
	for _, part := range []string{record.Date, record.Description, record.Vendor, record.TxnID, record.Debit, record.Credit, record.Balance} {
		if strings.TrimSpace(part) != "" {
			parts = append(parts, strings.TrimSpace(part))
		}
	}
	if record.Page > 0 {
		parts = append(parts, fmt.Sprintf("page %d", record.Page))
	}
	if len(parts) == 0 {
		return record.RawText
	}
	return strings.Join(parts, " | ")
}

func queryResultForArtifact(input commandInput, s step, state *executionState) (*pdfQueryResult, error) {
	if inputPath := optionalString(s, "inputPath", ""); inputPath != "" {
		if err := ensureManagedPath(input, inputPath); err != nil {
			return nil, err
		}
		data, err := os.ReadFile(inputPath)
		if err != nil {
			return nil, err
		}
		var result pdfQueryResult
		if err := json.Unmarshal(data, &result); err != nil {
			return nil, err
		}
		return normalizePDFQueryResult(&result), nil
	}
	if state.lastQueryResult == nil {
		return nil, errors.New("artifact export needs a prior document.queryPdfText result")
	}
	return state.lastQueryResult, nil
}

func tableResultForArtifact(input commandInput, s step, state *executionState) (*tableResult, error) {
	if rows := tableRowsFromArgs(s.Args); len(rows) > 0 {
		return normalizeTableResult(&tableResult{
			Summary:    "Table rows supplied by planner.",
			Columns:    tableColumnsFromRows(rows),
			Rows:       rows,
			Confidence: 1,
		}), nil
	}
	if inputPath := optionalString(s, "inputPath", ""); inputPath != "" {
		if err := ensureManagedPath(input, inputPath); err != nil {
			return nil, err
		}
		data, err := os.ReadFile(inputPath)
		if err != nil {
			return nil, err
		}
		var table tableResult
		if err := json.Unmarshal(data, &table); err == nil && (len(table.Rows) > 0 || len(table.Columns) > 0) {
			return normalizeTableResult(&table), nil
		}
		var result pdfQueryResult
		if err := json.Unmarshal(data, &result); err == nil {
			return tableFromPDFQueryResult(normalizePDFQueryResult(&result)), nil
		}
		return nil, fmt.Errorf("artifact.writeCsv input is not a table/query result: %s", inputPath)
	}
	if state.lastTableResult != nil {
		return normalizeTableResult(state.lastTableResult), nil
	}
	if state.lastQueryResult != nil {
		return tableFromPDFQueryResult(state.lastQueryResult), nil
	}
	return nil, errors.New("artifact.writeCsv needs prior data.inferTable result, explicit rows, or a compatible query result")
}

func tableRowsFromArgs(args map[string]any) []map[string]string {
	raw, ok := args["rows"]
	if !ok || raw == nil {
		return nil
	}
	var rows []map[string]string
	data, err := json.Marshal(raw)
	if err != nil {
		return nil
	}
	if err := json.Unmarshal(data, &rows); err == nil {
		return rows
	}
	var anyRows []map[string]any
	if err := json.Unmarshal(data, &anyRows); err != nil {
		return nil
	}
	for _, row := range anyRows {
		converted := map[string]string{}
		for key, value := range row {
			converted[key] = fmt.Sprint(value)
		}
		rows = append(rows, converted)
	}
	return rows
}

func inferTable(input commandInput, inputPath, instruction string) (*tableResult, error) {
	if fake := os.Getenv("AUC_TABLE_INFER_FAKE_RESPONSE"); fake != "" {
		data, err := os.ReadFile(fake)
		if err != nil {
			return nil, err
		}
		var result tableResult
		if err := json.Unmarshal(data, &result); err != nil {
			return nil, err
		}
		return normalizeTableResult(&result), nil
	}
	if table, err := inferTableDeterministically(inputPath); err == nil {
		return table, nil
	}
	data, err := os.ReadFile(inputPath)
	if err != nil {
		return nil, err
	}
	text := textFromAnyArtifact(data)
	if strings.TrimSpace(text) == "" {
		return nil, errors.New("data.inferTable needs non-empty extracted text")
	}
	apiKey := os.Getenv("OPENAI_API_KEY")
	if apiKey == "" {
		return nil, errors.New("OPENAI_API_KEY is required for data.inferTable")
	}
	model := getenv("OPENAI_MODEL", defaultModel)
	body := map[string]any{
		"model": model,
		"input": []map[string]any{
			{"role": "system", "content": []map[string]string{{"type": "input_text", "text": "Infer a structured table from file contents. Return columns and rows. Preserve existing tabular data when present. Use strings for all cell values. Do not invent rows."}}},
			{"role": "user", "content": []map[string]string{{"type": "input_text", "text": "Instruction: " + instruction + "\n\nContent:\n" + truncateForLog(text, 120000)}}},
		},
		"text": map[string]any{"format": map[string]any{
			"type":   "json_schema",
			"name":   "auc_table_result",
			"strict": true,
			"schema": tableResultSchema(),
		}},
	}
	addReasoning(body, highReasoning)
	requestData, err := json.Marshal(body)
	if err != nil {
		return nil, err
	}
	req, err := http.NewRequest("POST", "https://api.openai.com/v1/responses", bytes.NewReader(requestData))
	if err != nil {
		return nil, err
	}
	req.Header.Set("Authorization", "Bearer "+apiKey)
	req.Header.Set("Content-Type", "application/json")
	resp, err := (&http.Client{Timeout: 120 * time.Second}).Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	respData, _ := io.ReadAll(resp.Body)
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return nil, fmt.Errorf("table inference request failed with HTTP %d: %s", resp.StatusCode, string(respData))
	}
	outputText, err := responseOutputText(respData)
	if err != nil {
		return nil, err
	}
	var result tableResult
	if err := json.Unmarshal([]byte(outputText), &result); err != nil {
		return nil, err
	}
	return normalizeTableResult(&result), nil
}

func inferTableDeterministically(inputPath string) (*tableResult, error) {
	data, err := os.ReadFile(inputPath)
	if err != nil {
		return nil, err
	}
	ext := strings.ToLower(filepath.Ext(inputPath))
	if ext == ".csv" {
		return tableFromCSVBytes(data)
	}
	text := textFromAnyArtifact(data)
	if strings.TrimSpace(text) == "" {
		return nil, errors.New("empty content")
	}
	if strings.Contains(strings.Split(strings.TrimSpace(text), "\n")[0], ",") {
		if table, err := tableFromCSVBytes([]byte(text)); err == nil {
			return table, nil
		}
	}
	if strings.HasPrefix(strings.TrimSpace(text), "{") || strings.HasPrefix(strings.TrimSpace(text), "[") || ext == ".json" {
		if table, err := tableFromJSONBytes([]byte(text)); err == nil {
			return table, nil
		}
	}
	return nil, errors.New("no deterministic table inference available")
}

func tableFromCSVBytes(data []byte) (*tableResult, error) {
	reader := csv.NewReader(strings.NewReader(string(data)))
	reader.FieldsPerRecord = -1
	records, err := reader.ReadAll()
	if err != nil {
		return nil, err
	}
	if len(records) == 0 {
		return nil, errors.New("CSV has no rows")
	}
	columns := records[0]
	if len(columns) == 0 {
		return nil, errors.New("CSV has no columns")
	}
	var rows []map[string]string
	for _, record := range records[1:] {
		row := map[string]string{}
		for i, column := range columns {
			if i < len(record) {
				row[column] = record[i]
			} else {
				row[column] = ""
			}
		}
		rows = append(rows, row)
	}
	return normalizeTableResult(&tableResult{Summary: "Preserved existing CSV rows.", Columns: columns, Rows: rows, Confidence: 1}), nil
}

func tableFromJSONBytes(data []byte) (*tableResult, error) {
	var value any
	if err := json.Unmarshal(data, &value); err != nil {
		return nil, err
	}
	var rows []map[string]string
	switch typed := value.(type) {
	case []any:
		for _, item := range typed {
			if object, ok := item.(map[string]any); ok {
				rows = append(rows, flattenObject(object))
			}
		}
	case map[string]any:
		for _, nested := range typed {
			if array, ok := nested.([]any); ok {
				for _, item := range array {
					if object, ok := item.(map[string]any); ok {
						rows = append(rows, flattenObject(object))
					}
				}
				if len(rows) > 0 {
					break
				}
			}
		}
		if len(rows) == 0 {
			rows = append(rows, flattenObject(typed))
		}
	}
	if len(rows) == 0 {
		return nil, errors.New("JSON did not contain object rows")
	}
	return normalizeTableResult(&tableResult{Summary: "Flattened JSON into table rows.", Columns: tableColumnsFromRows(rows), Rows: rows, Confidence: 0.9}), nil
}

func flattenObject(object map[string]any) map[string]string {
	row := map[string]string{}
	var walk func(prefix string, value any)
	walk = func(prefix string, value any) {
		switch typed := value.(type) {
		case map[string]any:
			for key, nested := range typed {
				name := key
				if prefix != "" {
					name = prefix + "." + key
				}
				walk(name, nested)
			}
		case []any:
			data, _ := json.Marshal(typed)
			row[prefix] = string(data)
		default:
			row[prefix] = fmt.Sprint(typed)
		}
	}
	walk("", object)
	return row
}

func textFromAnyArtifact(data []byte) string {
	var doc textDocument
	if err := json.Unmarshal(data, &doc); err == nil && (doc.Text != "" || len(doc.Pages) > 0) {
		if doc.Text != "" {
			return doc.Text
		}
		var parts []string
		for _, page := range doc.Pages {
			parts = append(parts, page.Text)
		}
		return strings.Join(parts, "\n\n")
	}
	var pdfDoc pdfTextDocument
	if err := json.Unmarshal(data, &pdfDoc); err == nil && len(pdfDoc.Pages) > 0 {
		var parts []string
		for _, page := range pdfDoc.Pages {
			parts = append(parts, page.Text)
		}
		return strings.Join(parts, "\n\n")
	}
	return string(data)
}

func normalizeTableResult(result *tableResult) *tableResult {
	if result == nil {
		return &tableResult{Columns: []string{}, Rows: []map[string]string{}, Notes: []string{}}
	}
	if result.Columns == nil {
		result.Columns = tableColumnsFromRows(result.Rows)
	}
	result.Columns = uniqueStrings(result.Columns)
	if result.Rows == nil {
		result.Rows = []map[string]string{}
	}
	for i, row := range result.Rows {
		if row == nil {
			result.Rows[i] = map[string]string{}
		}
	}
	if result.Notes == nil {
		result.Notes = []string{}
	}
	if result.Confidence == 0 && len(result.Rows) > 0 {
		result.Confidence = 0.75
	}
	return result
}

func tableColumnsFromRows(rows []map[string]string) []string {
	seen := map[string]bool{}
	var columns []string
	for _, row := range rows {
		for key := range row {
			if key == "" || seen[key] {
				continue
			}
			seen[key] = true
			columns = append(columns, key)
		}
	}
	sort.Strings(columns)
	return columns
}

func tableFromPDFQueryResult(result *pdfQueryResult) *tableResult {
	result = normalizePDFQueryResult(result)
	columns := []string{"date", "description", "vendor", "txn_id", "debit", "credit", "balance", "page", "raw_text"}
	var rows []map[string]string
	for _, record := range result.Records {
		rows = append(rows, map[string]string{
			"date":        record.Date,
			"description": record.Description,
			"vendor":      record.Vendor,
			"txn_id":      record.TxnID,
			"debit":       record.Debit,
			"credit":      record.Credit,
			"balance":     record.Balance,
			"page":        strconv.Itoa(record.Page),
			"raw_text":    record.RawText,
		})
	}
	return normalizeTableResult(&tableResult{Summary: result.Answer, Columns: columns, Rows: rows, Confidence: result.Confidence, Notes: result.Notes})
}

func writeTableCSV(path string, result *tableResult) error {
	result = normalizeTableResult(result)
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	file, err := os.Create(path)
	if err != nil {
		return err
	}
	defer file.Close()
	writer := csv.NewWriter(file)
	defer writer.Flush()
	if len(result.Columns) == 0 {
		return errors.New("table result has no columns")
	}
	if err := writer.Write(result.Columns); err != nil {
		return err
	}
	for _, row := range result.Rows {
		values := make([]string, len(result.Columns))
		for i, column := range result.Columns {
			values[i] = row[column]
		}
		if err := writer.Write(values); err != nil {
			return err
		}
	}
	return writer.Error()
}

func markdownFromTableResult(result *tableResult) string {
	result = normalizeTableResult(result)
	var builder strings.Builder
	if result.Summary != "" {
		builder.WriteString(result.Summary)
		builder.WriteString("\n\n")
	}
	if len(result.Columns) > 0 {
		builder.WriteString("| ")
		builder.WriteString(strings.Join(result.Columns, " | "))
		builder.WriteString(" |\n| ")
		for i := range result.Columns {
			if i > 0 {
				builder.WriteString(" | ")
			}
			builder.WriteString("---")
		}
		builder.WriteString(" |\n")
		for _, row := range result.Rows {
			builder.WriteString("| ")
			for i, column := range result.Columns {
				if i > 0 {
					builder.WriteString(" | ")
				}
				builder.WriteString(strings.ReplaceAll(row[column], "|", "\\|"))
			}
			builder.WriteString(" |\n")
		}
	}
	return strings.TrimSpace(builder.String())
}

func looksLikeTableResultPath(path string) bool {
	lower := strings.ToLower(path)
	return strings.Contains(lower, "table") || strings.Contains(lower, "structured") || strings.Contains(lower, "records")
}

func writeJSONFile(path string, value any) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	data, err := json.MarshalIndent(value, "", "  ")
	if err != nil {
		return err
	}
	return os.WriteFile(path, data, 0o644)
}

func writeQueryCSV(path string, result *pdfQueryResult) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	file, err := os.Create(path)
	if err != nil {
		return err
	}
	defer file.Close()
	writer := csv.NewWriter(file)
	defer writer.Flush()
	if err := writer.Write([]string{"date", "description", "vendor", "txn_id", "debit", "credit", "balance", "page", "raw_text"}); err != nil {
		return err
	}
	for _, record := range result.Records {
		if err := writer.Write([]string{
			record.Date,
			record.Description,
			record.Vendor,
			record.TxnID,
			record.Debit,
			record.Credit,
			record.Balance,
			strconv.Itoa(record.Page),
			record.RawText,
		}); err != nil {
			return err
		}
	}
	return writer.Error()
}

func writeTextPDF(path, text string) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	lines := wrapLines(strings.Split(text, "\n"), 92)
	if len(lines) > 42 {
		lines = lines[:42]
		lines = append(lines, "... truncated")
	}
	var stream strings.Builder
	stream.WriteString("BT\n/F1 10 Tf\n50 750 Td\n14 TL\n")
	for _, line := range lines {
		stream.WriteString("(" + escapePDFText(line) + ") Tj\nT*\n")
	}
	stream.WriteString("ET\n")
	objects := []string{
		"<< /Type /Catalog /Pages 2 0 R >>",
		"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
		"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
		"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
		fmt.Sprintf("<< /Length %d >>\nstream\n%sendstream", len(stream.String()), stream.String()),
	}
	var pdf strings.Builder
	pdf.WriteString("%PDF-1.4\n")
	offsets := []int{0}
	for i, object := range objects {
		offsets = append(offsets, len(pdf.String()))
		pdf.WriteString(fmt.Sprintf("%d 0 obj\n%s\nendobj\n", i+1, object))
	}
	xref := len(pdf.String())
	pdf.WriteString(fmt.Sprintf("xref\n0 %d\n", len(objects)+1))
	pdf.WriteString("0000000000 65535 f \n")
	for _, offset := range offsets[1:] {
		pdf.WriteString(fmt.Sprintf("%010d 00000 n \n", offset))
	}
	pdf.WriteString(fmt.Sprintf("trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n", len(objects)+1, xref))
	return os.WriteFile(path, []byte(pdf.String()), 0o644)
}

func wrapLines(lines []string, width int) []string {
	var wrapped []string
	for _, line := range lines {
		line = strings.TrimSpace(line)
		for len(line) > width {
			wrapped = append(wrapped, line[:width])
			line = strings.TrimSpace(line[width:])
		}
		wrapped = append(wrapped, line)
	}
	return wrapped
}

func escapePDFText(value string) string {
	value = strings.ReplaceAll(value, "\\", "\\\\")
	value = strings.ReplaceAll(value, "(", "\\(")
	value = strings.ReplaceAll(value, ")", "\\)")
	return value
}

func convertPDFToDocx(inputPDF, outputDocx string) error {
	if err := verifyPDF(inputPDF); err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(outputDocx), 0o755); err != nil {
		return err
	}
	soffice, err := findExecutable("soffice", "/opt/homebrew/bin/soffice", "/usr/local/bin/soffice", "/Applications/LibreOffice.app/Contents/MacOS/soffice")
	if err != nil {
		return convertPDFToDocxViaText(inputPDF, outputDocx)
	}
	output, err := runCommandOutput(soffice, "--headless", "--convert-to", "docx", "--outdir", filepath.Dir(outputDocx), inputPDF)
	if err != nil {
		return convertPDFToDocxViaText(inputPDF, outputDocx)
	}
	generated := filepath.Join(filepath.Dir(outputDocx), strings.TrimSuffix(filepath.Base(inputPDF), filepath.Ext(inputPDF))+".docx")
	if _, err := os.Stat(generated); err != nil {
		if _, outputErr := os.Stat(outputDocx); outputErr == nil {
			return nil
		}
		if fallbackErr := convertPDFToDocxViaText(inputPDF, outputDocx); fallbackErr != nil {
			if strings.TrimSpace(output) != "" {
				return fmt.Errorf("LibreOffice did not create DOCX output (%s), and text fallback failed: %w", strings.TrimSpace(output), fallbackErr)
			}
			return fmt.Errorf("LibreOffice did not create DOCX output, and text fallback failed: %w", fallbackErr)
		}
		return nil
	}
	if generated != outputDocx {
		_ = os.Remove(outputDocx)
		if err := os.Rename(generated, outputDocx); err != nil {
			return err
		}
	}
	return nil
}

func convertPDFToDocxViaText(inputPDF, outputDocx string) error {
	pdftotext, err := findExecutable("pdftotext", "/opt/homebrew/bin/pdftotext", "/usr/local/bin/pdftotext")
	if err != nil {
		return errors.New("PDF to DOCX conversion requires LibreOffice PDF export or pdftotext plus pandoc")
	}
	pandoc, err := findExecutable("pandoc", "/opt/homebrew/bin/pandoc", "/usr/local/bin/pandoc")
	if err != nil {
		return errors.New("PDF to DOCX text fallback requires pandoc")
	}
	tmpText := strings.TrimSuffix(outputDocx, filepath.Ext(outputDocx)) + ".txt"
	defer os.Remove(tmpText)
	if err := runCommand(pdftotext, "-layout", inputPDF, tmpText); err != nil {
		return err
	}
	if err := verifyNonEmpty(tmpText); err != nil {
		return err
	}
	if err := runCommand(pandoc, tmpText, "-o", outputDocx); err != nil {
		return err
	}
	return verifyDocx(outputDocx)
}

func convertDocxToPDF(inputDocx, outputPDF string) error {
	if err := verifyDocx(inputDocx); err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(outputPDF), 0o755); err != nil {
		return err
	}
	soffice, err := findExecutable("soffice", "/opt/homebrew/bin/soffice", "/usr/local/bin/soffice", "/Applications/LibreOffice.app/Contents/MacOS/soffice")
	if err != nil {
		return errors.New("LibreOffice soffice is required for DOCX to PDF conversion")
	}
	if err := runCommand(soffice, "--headless", "--convert-to", "pdf", "--outdir", filepath.Dir(outputPDF), inputDocx); err != nil {
		return err
	}
	generated := filepath.Join(filepath.Dir(outputPDF), strings.TrimSuffix(filepath.Base(inputDocx), filepath.Ext(inputDocx))+".pdf")
	if generated != outputPDF {
		_ = os.Remove(outputPDF)
		if err := os.Rename(generated, outputPDF); err != nil {
			return err
		}
	}
	return nil
}

func composeMailDraft(input commandInput, s step) (string, error) {
	to := requiredString(s, "to")
	subject := optionalString(s, "subject", "Document")
	body := optionalString(s, "body", "Attached is the converted document.")
	attachments := stringSlice(s.Args["attachments"])
	if len(attachments) == 0 {
		return "", errors.New("mail.composeDraft requires at least one attachment")
	}
	for _, attachment := range attachments {
		if err := ensureReadablePath(input, attachment); err != nil {
			return "", err
		}
		if err := verifyNonEmpty(attachment); err != nil {
			return "", fmt.Errorf("attachment is invalid: %w", err)
		}
	}

	var script strings.Builder
	script.WriteString(`tell application "Mail"
set newMessage to make new outgoing message with properties {visible:true, subject:` + appleScriptString(subject) + `, content:` + appleScriptString(body+"\n") + `}
tell newMessage
make new to recipient at end of to recipients with properties {address:` + appleScriptString(to) + `}
`)
	for _, attachment := range attachments {
		script.WriteString(`make new attachment with properties {file name:POSIX file ` + appleScriptString(attachment) + `} at after last paragraph
`)
	}
	script.WriteString(`end tell
activate
return id of newMessage
end tell`)
	output, err := runCommandOutput("/usr/bin/osascript", "-e", script.String())
	return strings.TrimSpace(output), err
}

func sendMailDraft(draftID string) error {
	script := `tell application "Mail"
set targetID to ` + appleScriptString(draftID) + `
repeat with candidate in outgoing messages
if (id of candidate as string) is targetID then
send candidate
return "sent"
end if
end repeat
error "Draft not found."
end tell`
	_, err := runCommandOutput("/usr/bin/osascript", "-e", script)
	return err
}

func resolveContact(name string) (*contactResult, error) {
	name = strings.TrimSpace(name)
	if name == "" {
		return nil, errors.New("contact.resolve needs a contact name, email, or phone number")
	}
	if strings.Contains(name, "@") {
		return &contactResult{Name: name, Email: name, Values: []string{name}}, nil
	}
	if looksLikePhoneHandle(name) {
		return &contactResult{Name: name, Phone: name, Values: []string{name}}, nil
	}

	script := `tell application "Contacts"
set queryName to ` + appleScriptString(name) + `
set matches to {}
repeat with personRecord in people
	set fullName to (name of personRecord as string)
	if fullName contains queryName then
		set candidateValues to {}
		repeat with emailValue in emails of personRecord
			set end of candidateValues to (value of emailValue as string)
		end repeat
		repeat with phoneValue in phones of personRecord
			set end of candidateValues to (value of phoneValue as string)
		end repeat
		set end of matches to fullName & tab & (candidateValues as string)
	end if
end repeat
set AppleScript's text item delimiters to linefeed
return matches as string
end tell`
	output, err := runCommandOutput("/usr/bin/osascript", "-e", script)
	if err != nil || strings.TrimSpace(output) == "" {
		// Contacts permissions are user-controlled. Keep planning useful by returning
		// a confirmation-ready unresolved candidate instead of treating lookup as fatal.
		return &contactResult{Name: name, Values: []string{name}}, nil
	}
	lines := nonEmptyStrings(strings.Split(strings.TrimSpace(output), "\n"))
	if len(lines) > 1 {
		return nil, fmt.Errorf("ambiguous contact %q; candidates: %s", name, strings.Join(contactCandidateNames(lines), ", "))
	}
	parts := strings.SplitN(lines[0], "\t", 2)
	result := &contactResult{Name: strings.TrimSpace(parts[0])}
	if result.Name == "" {
		result.Name = name
	}
	if len(parts) > 1 {
		result.Values = splitAppleScriptList(parts[1])
		for _, value := range result.Values {
			if result.Email == "" && strings.Contains(value, "@") {
				result.Email = value
			}
			if result.Phone == "" && looksLikePhoneHandle(value) {
				result.Phone = value
			}
		}
	}
	if len(result.Values) == 0 {
		result.Values = []string{result.Name}
	}
	return result, nil
}

func prepareMessageDraft(input commandInput, s step, state *executionState) (*messageDraft, error) {
	to := messageRecipient(s)
	recipientName := to
	if state != nil && state.lastContact != nil {
		if handle := preferredMessageHandle(state.lastContact); handle != "" {
			to = handle
		}
		if state.lastContact.Name != "" {
			recipientName = state.lastContact.Name
		}
	}
	if strings.TrimSpace(to) == "" {
		return nil, errors.New("message.sendDraft needs a recipient handle, phone number, email, or contact name")
	}
	body := optionalString(s, "body", optionalString(s, "text", ""))
	if strings.TrimSpace(body) == "" {
		body = "Sharing the requested file."
	}
	attachments := stringSlice(s.Args["attachments"])
	for _, attachment := range attachments {
		if err := ensureReadablePath(input, attachment); err != nil {
			return nil, err
		}
		if err := verifyNonEmpty(attachment); err != nil {
			return nil, fmt.Errorf("attachment is invalid: %w", err)
		}
	}
	return &messageDraft{
		RecipientName: strings.TrimSpace(recipientName),
		Handle:        strings.TrimSpace(to),
		Body:          body,
		Attachments:   attachments,
	}, nil
}

func preferredMessageHandle(contact *contactResult) string {
	if contact == nil {
		return ""
	}
	if strings.TrimSpace(contact.Phone) != "" {
		return strings.TrimSpace(contact.Phone)
	}
	if strings.TrimSpace(contact.Email) != "" {
		return strings.TrimSpace(contact.Email)
	}
	for _, value := range contact.Values {
		if looksLikePhoneHandle(value) {
			return strings.TrimSpace(value)
		}
	}
	for _, value := range contact.Values {
		if strings.Contains(value, "@") {
			return strings.TrimSpace(value)
		}
	}
	if strings.TrimSpace(contact.Name) != "" {
		return strings.TrimSpace(contact.Name)
	}
	return ""
}

func messageConfirmationSummary(draft *messageDraft) string {
	to := "recipient"
	if draft != nil {
		to = draft.RecipientName
		if to == "" {
			to = draft.Handle
		}
	}
	var attachmentNames []string
	if draft != nil {
		for _, attachment := range draft.Attachments {
			attachmentNames = append(attachmentNames, filepath.Base(attachment))
		}
	}
	if len(attachmentNames) == 0 {
		return "Ready to send an iMessage to " + to + ". Explicit confirmation is required."
	}
	return fmt.Sprintf("Ready to send %s to %s via iMessage. Explicit confirmation is required.", strings.Join(attachmentNames, ", "), to)
}

func sendPreparedMessage(draft *messageDraft) error {
	if draft == nil || strings.TrimSpace(draft.Handle) == "" {
		return errors.New("message.sendDraft needs a recipient handle, phone number, email, or contact name")
	}
	var script strings.Builder
	script.WriteString(`tell application "Messages"
set targetService to 1st service whose service type = iMessage
set targetBuddy to buddy ` + appleScriptString(draft.Handle) + ` of targetService
send ` + appleScriptString(draft.Body) + ` to targetBuddy
`)
	for _, attachment := range draft.Attachments {
		script.WriteString(`send POSIX file ` + appleScriptString(attachment) + ` to targetBuddy
`)
	}
	script.WriteString(`activate
return "sent"
end tell`)
	_, err := runCommandOutput("/usr/bin/osascript", "-e", script.String())
	return err
}

func messageRecipient(s step) string {
	return optionalString(s, "handle", optionalString(s, "to", optionalString(s, "recipient", optionalString(s, "contactName", optionalString(s, "name", "")))))
}

func looksLikePhoneHandle(value string) bool {
	cleaned := strings.TrimSpace(value)
	if cleaned == "" {
		return false
	}
	digits := 0
	for _, r := range cleaned {
		if r >= '0' && r <= '9' {
			digits++
		}
	}
	return digits >= 7 || strings.HasPrefix(cleaned, "+")
}

func contactCandidateNames(lines []string) []string {
	var names []string
	for _, line := range lines {
		name := strings.TrimSpace(strings.SplitN(line, "\t", 2)[0])
		if name != "" {
			names = append(names, name)
		}
	}
	return names
}

func splitAppleScriptList(value string) []string {
	value = strings.ReplaceAll(value, "\r", ",")
	value = strings.ReplaceAll(value, "\n", ",")
	parts := strings.FieldsFunc(value, func(r rune) bool {
		return r == ',' || r == ';'
	})
	return nonEmptyStrings(parts)
}

func verifyPDF(path string) error {
	data, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	if len(data) == 0 {
		return errors.New("PDF is empty")
	}
	if !bytes.HasPrefix(data, []byte("%PDF")) {
		return errors.New("file does not start with %PDF")
	}
	return nil
}

func verifyDocx(path string) error {
	data, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	if len(data) < 4 {
		return errors.New("DOCX is empty or too small")
	}
	if !bytes.HasPrefix(data, []byte("PK")) {
		return errors.New("DOCX does not have a ZIP header")
	}
	return nil
}

func verifyNonEmpty(path string) error {
	info, err := os.Stat(path)
	if err != nil {
		return err
	}
	if info.Size() <= 0 {
		return errors.New("file is empty")
	}
	return nil
}

func runOpen(target string) error {
	if target == "" {
		return errors.New("open target is required")
	}
	return runCommand("/usr/bin/open", target)
}

func runCommand(path string, args ...string) error {
	_, err := runCommandOutput(path, args...)
	return err
}

func runCommandOutput(path string, args ...string) (string, error) {
	cmd := exec.Command(path, args...)
	output, err := cmd.CombinedOutput()
	if err != nil {
		return "", fmt.Errorf("%s: %s", err, strings.TrimSpace(string(output)))
	}
	return string(output), nil
}

func findExecutable(name string, candidates ...string) (string, error) {
	if path, err := exec.LookPath(name); err == nil {
		return path, nil
	}
	for _, candidate := range candidates {
		if info, err := os.Stat(candidate); err == nil && !info.IsDir() {
			return candidate, nil
		}
	}
	return "", errors.New("executable not found: " + name)
}

func requiredString(s step, key string) string {
	value := optionalString(s, key, "")
	if value == "" {
		panic(fmt.Sprintf("%s requires %s", s.Tool, key))
	}
	return value
}

func requiredPathString(s step) string {
	value := firstString(s, "path", "inputPath", "outputPath")
	if value == "" {
		panic(fmt.Sprintf("%s requires path", s.Tool))
	}
	return value
}

func firstString(s step, keys ...string) string {
	for _, key := range keys {
		if value := optionalString(s, key, ""); value != "" {
			return value
		}
	}
	return ""
}

func optionalString(s step, key, fallback string) string {
	value, ok := s.Args[key]
	if !ok || value == nil {
		return fallback
	}
	switch typed := value.(type) {
	case string:
		return typed
	case fmt.Stringer:
		return typed.String()
	default:
		return fmt.Sprint(typed)
	}
}

func optionalInt(s step, key string, fallback int) int {
	value, ok := s.Args[key]
	if !ok || value == nil {
		return fallback
	}
	switch typed := value.(type) {
	case float64:
		return int(typed)
	case int:
		return typed
	case string:
		parsed, err := strconv.Atoi(typed)
		if err == nil {
			return parsed
		}
	}
	return fallback
}

func optionalInt64(s step, key string, fallback int64) int64 {
	value, ok := s.Args[key]
	if !ok || value == nil {
		return fallback
	}
	switch typed := value.(type) {
	case float64:
		return int64(typed)
	case int:
		return int64(typed)
	case int64:
		return typed
	case string:
		parsed, err := strconv.ParseInt(strings.TrimSpace(typed), 10, 64)
		if err == nil {
			return parsed
		}
	}
	return fallback
}

func optionalBool(s step, key string, fallback bool) bool {
	value, ok := s.Args[key]
	if !ok || value == nil {
		return fallback
	}
	switch typed := value.(type) {
	case bool:
		return typed
	case string:
		parsed, err := strconv.ParseBool(strings.TrimSpace(typed))
		if err == nil {
			return parsed
		}
	}
	return fallback
}

func stringSlice(value any) []string {
	switch typed := value.(type) {
	case []any:
		return nonEmptyStringSlice(typed)
	case []string:
		return nonEmptyStrings(typed)
	case string:
		if strings.TrimSpace(typed) == "" {
			return nil
		}
		return []string{strings.TrimSpace(typed)}
	default:
		return nil
	}
}

func nonEmptyStringSlice(values []any) []string {
	var result []string
	for _, item := range values {
		if item == nil {
			continue
		}
		value := strings.TrimSpace(fmt.Sprint(item))
		if value == "" || value == "<nil>" {
			continue
		}
		result = append(result, value)
	}
	return result
}

func nonEmptyStrings(values []string) []string {
	var result []string
	for _, value := range values {
		value = strings.TrimSpace(value)
		if value != "" {
			result = append(result, value)
		}
	}
	return result
}

func appleScriptString(value string) string {
	escaped := strings.ReplaceAll(value, "\\", "\\\\")
	escaped = strings.ReplaceAll(escaped, "\"", "\\\"")
	return "\"" + escaped + "\""
}

func emit(kind string, stage *string, message string, progress float64, artifactPaths []string) {
	if artifactPaths == nil {
		artifactPaths = []string{}
	}
	writeJSON(event{
		Kind:          kind,
		Stage:         stage,
		Message:       message,
		Progress:      progress,
		ArtifactPaths: artifactPaths,
	})
}

func emitContext(stage *string, message string, progress float64, artifactPaths []string, items ...contextItem) {
	if artifactPaths == nil {
		artifactPaths = []string{}
	}
	writeJSON(event{
		Kind:          "contextUpdated",
		Stage:         stage,
		Message:       message,
		Progress:      progress,
		ArtifactPaths: artifactPaths,
		ContextItems:  items,
	})
}

func newContextItem(kind, label, value, path, source string, confidence float64, actions []string) contextItem {
	var pathPtr *string
	if path != "" {
		clean := expandHome(path)
		pathPtr = &clean
		value = clean
	}
	if label == "" && path != "" {
		label = filepath.Base(path)
	}
	if value == "" {
		value = label
	}
	if confidence <= 0 {
		confidence = 1
	}
	idSeed := kind + ":" + value
	idSeed = strings.Trim(idSeed, ":")
	if idSeed == "" {
		idSeed = kind + ":" + time.Now().UTC().Format(time.RFC3339Nano)
	}
	return contextItem{
		ID:               idSeed,
		Kind:             kind,
		Label:            label,
		Value:            value,
		Path:             pathPtr,
		Source:           source,
		CreatedAt:        time.Now().UTC().Format(time.RFC3339),
		Confidence:       confidence,
		SupportedActions: actions,
	}
}

func fileContextItem(path, source string) contextItem {
	actions := []string{"open", "summarize", "query", "extract", "send"}
	return newContextItem("file", filepath.Base(path), path, path, source, 1, actions)
}

func artifactContextItem(path, source string) contextItem {
	actions := []string{"open", "send"}
	ext := strings.ToLower(filepath.Ext(path))
	if ext == ".csv" {
		actions = []string{"open", "send", "summarize"}
	}
	return newContextItem("artifact", filepath.Base(path), path, path, source, 1, actions)
}

func shortAnswerLabel(answer string) string {
	answer = strings.TrimSpace(strings.ReplaceAll(answer, "\n", " "))
	if answer == "" {
		return "Result"
	}
	runes := []rune(answer)
	if len(runes) > 72 {
		return string(runes[:72]) + "..."
	}
	return answer
}

func logPlan(label string, p *plan) {
	if p == nil {
		logf("%s: nil plan", label)
		return
	}
	tools := make([]string, 0, len(p.Steps))
	for _, s := range p.Steps {
		tools = append(tools, s.Tool)
	}
	logf(
		"%s: status=%s confidence=%.2f missing=%v ambiguities=%v tools=%v",
		label,
		p.Status,
		p.Confidence,
		p.MissingSlots,
		p.Ambiguities,
		tools,
	)
}

func logStep(label string, index int, s step) {
	data, err := json.Marshal(s.Args)
	if err != nil {
		logf("%s index=%d id=%s tool=%s args=<marshal failed: %v>", label, index, s.ID, s.Tool, err)
		return
	}
	logf("%s index=%d id=%s tool=%s args=%s", label, index, s.ID, s.Tool, truncateForLog(string(data), 1500))
}

func logf(format string, args ...any) {
	message := time.Now().Format(time.RFC3339Nano) + " " + fmt.Sprintf(format, args...)
	fmt.Fprintln(os.Stderr, "[auc-planner] "+message)
	logPath := os.Getenv("AUC_PLANNER_LOG_FILE")
	if logPath == "" {
		return
	}
	if err := os.MkdirAll(filepath.Dir(logPath), 0o755); err != nil {
		return
	}
	file, err := os.OpenFile(logPath, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o644)
	if err != nil {
		return
	}
	defer file.Close()
	_, _ = fmt.Fprintln(file, message)
}

func truncateForLog(value string, limit int) string {
	value = strings.ReplaceAll(value, "\n", "\\n")
	if limit <= 0 || len(value) <= limit {
		return value
	}
	return value[:limit] + "...<truncated>"
}

func writeJSON(value any) {
	data, err := json.Marshal(value)
	if err != nil {
		fail(err.Error())
	}
	fmt.Println(string(data))
}

func fail(message string) {
	_ = json.NewEncoder(os.Stdout).Encode(envelope{Error: message})
	os.Exit(1)
}

func getenv(key, fallback string) string {
	if value := os.Getenv(key); value != "" {
		return value
	}
	return fallback
}

func addReasoning(body map[string]any, effort string) {
	effort = normalizeReasoningEffort(effort)
	if effort == "" {
		return
	}
	body["reasoning"] = map[string]any{"effort": effort}
}

func planningReasoningEffort(input commandInput) string {
	if override := normalizeReasoningEffort(os.Getenv("OPENAI_FORCE_REASONING_EFFORT")); override != "" {
		return override
	}
	defaultEffort := getenvNormalizedReasoning("OPENAI_REASONING_EFFORT", defaultReasoning)
	if input.RiskOverride == "high" || promptNeedsHighReasoning(input.Prompt) {
		return maxReasoningEffort(defaultEffort, getenvNormalizedReasoning("OPENAI_HIGH_RISK_REASONING_EFFORT", highReasoning))
	}
	return defaultEffort
}

func pdfQueryReasoningEffort(query string) string {
	if override := normalizeReasoningEffort(os.Getenv("OPENAI_FORCE_REASONING_EFFORT")); override != "" {
		return override
	}
	defaultEffort := getenvNormalizedReasoning("OPENAI_REASONING_EFFORT", defaultReasoning)
	if override := normalizeReasoningEffort(os.Getenv("OPENAI_PDF_QUERY_REASONING_EFFORT")); override != "" {
		return maxReasoningEffort(defaultEffort, override)
	}
	if promptNeedsHighReasoning(query) {
		return maxReasoningEffort(defaultEffort, getenvNormalizedReasoning("OPENAI_HIGH_RISK_REASONING_EFFORT", highReasoning))
	}
	return defaultEffort
}

func markdownReasoningEffort() string {
	if override := normalizeReasoningEffort(os.Getenv("OPENAI_MARKDOWN_REASONING_EFFORT")); override != "" {
		return override
	}
	return outputReasoning
}

func getenvNormalizedReasoning(key, fallback string) string {
	if value := normalizeReasoningEffort(os.Getenv(key)); value != "" {
		return value
	}
	return fallback
}

func normalizeReasoningEffort(value string) string {
	value = strings.ToLower(strings.TrimSpace(value))
	switch value {
	case "none", "minimal", "low", "medium", "high", "xhigh":
		return value
	default:
		return ""
	}
}

func maxReasoningEffort(a, b string) string {
	if reasoningRank(b) > reasoningRank(a) {
		return b
	}
	return a
}

func reasoningRank(value string) int {
	switch normalizeReasoningEffort(value) {
	case "none":
		return 0
	case "minimal":
		return 1
	case "low":
		return 2
	case "medium":
		return 3
	case "high":
		return 4
	case "xhigh":
		return 5
	default:
		return -1
	}
}

func promptNeedsHighReasoning(prompt string) bool {
	lower := strings.ToLower(prompt)
	highSignalTerms := []string{
		"bank statement",
		"transaction",
		"transactions",
		"highest",
		"total",
		"vendor",
		"charge",
		"charges",
		"invoice",
		"financial",
		"tax",
		"receipt",
		"query pdf",
		"pdf query",
		"send",
		"email",
		"mail",
		"recipient",
		"run anyway",
	}
	for _, term := range highSignalTerms {
		if strings.Contains(lower, term) {
			return true
		}
	}
	return false
}

func strPtr(value string) *string {
	return &value
}

func containsString(values []string, needle string) bool {
	for _, value := range values {
		if value == needle {
			return true
		}
	}
	return false
}

func uniqueStrings(values []string) []string {
	seen := map[string]bool{}
	var unique []string
	for _, value := range values {
		if value == "" || seen[value] {
			continue
		}
		seen[value] = true
		unique = append(unique, value)
	}
	return unique
}
