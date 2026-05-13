package main

import (
	"archive/zip"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"time"
)

func toolsOf(steps []step) []string {
	tools := make([]string, 0, len(steps))
	for _, s := range steps {
		tools = append(tools, s.Tool)
	}
	return tools
}

func TestValidateStepSafetyBlocksRiskyBrowserAction(t *testing.T) {
	input := commandInput{Prompt: "use browser to login and update account settings"}
	err := validateStepSafety(input, step{
		Tool: "browser.open",
		Args: map[string]any{"url": "https://example.com/account"},
	})
	if err == nil {
		t.Fatal("expected risky browser action to be blocked")
	}
	if !strings.Contains(err.Error(), "risky browser action") {
		t.Fatalf("expected risky browser action error, got %v", err)
	}
}

func TestValidateStepSafetyAllowsPublicBrowserSearch(t *testing.T) {
	input := commandInput{Prompt: "search for Attention Is All You Need paper"}
	err := validateStepSafety(input, step{
		Tool: "browser.search",
		Args: map[string]any{"query": "Attention Is All You Need paper PDF"},
	})
	if err != nil {
		t.Fatalf("expected public browser search to pass, got %v", err)
	}
}

func TestBrowserSearchUsesRenderedSidecarObservation(t *testing.T) {
	root := t.TempDir()
	sidecar := filepath.Join(root, "fake-sidecar.mjs")
	if err := os.WriteFile(sidecar, []byte(`
let body = "";
for await (const chunk of process.stdin) body += chunk;
const input = JSON.parse(body);
console.log(JSON.stringify({
  action: input.action,
  url: "https://duckduckgo.com/?q=test",
  title: "Search",
  text: "Rendered search results",
  links: [{ text: "Paper PDF", url: "https://example.com/paper.pdf" }],
  buttons: ["Search"],
  forms: ["Search form"],
  downloads: [],
  screenshotPath: "",
  error: ""
}));
`), 0o755); err != nil {
		t.Fatal(err)
	}
	t.Setenv("AUC_BROWSER_SIDECAR", sidecar)

	state := &executionState{}
	_, err := executeStep(commandInput{
		Prompt:        "search for a paper pdf",
		OutputRoot:    filepath.Join(root, "out"),
		WorkspaceRoot: filepath.Join(root, "work"),
	}, step{
		Tool: "browser.search",
		Args: map[string]any{"query": "paper pdf"},
	}, state)
	if err != nil {
		t.Fatalf("expected browser.search to use sidecar, got %v", err)
	}
	if state.lastBrowser == nil || state.lastBrowser.Title != "Search" {
		t.Fatalf("expected browser observation to be recorded, got %#v", state.lastBrowser)
	}
	if len(state.lastLinks) != 1 || state.lastLinks[0] != "https://example.com/paper.pdf" {
		t.Fatalf("expected sidecar links to seed state, got %#v", state.lastLinks)
	}
}

func TestAllowedToolsIncludesProductionBrowserActions(t *testing.T) {
	tools := map[string]bool{}
	for _, tool := range allowedTools() {
		tools[tool] = true
	}
	for _, tool := range []string{
		"browser.navigate",
		"browser.observe",
		"browser.click",
		"browser.type",
		"browser.scroll",
		"browser.waitFor",
		"browser.download",
		"browser.goBack",
		"document.summarize",
	} {
		if !tools[tool] {
			t.Fatalf("expected allowed tool %s", tool)
		}
	}
}

func TestDownloadFileRejectsBadHTTPStatus(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.Error(w, "nope", http.StatusNotFound)
	}))
	defer server.Close()

	err := downloadFile(server.URL+"/paper.pdf", filepath.Join(t.TempDir(), "paper.pdf"))
	if err == nil || !strings.Contains(err.Error(), "HTTP 404") {
		t.Fatalf("expected HTTP status rejection, got %v", err)
	}
}

func TestDownloadFileRejectsHTMLWhenPDFExpected(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "text/html")
		_, _ = w.Write([]byte("<html>not a pdf</html>"))
	}))
	defer server.Close()

	err := downloadFile(server.URL+"/paper.pdf", filepath.Join(t.TempDir(), "paper.pdf"))
	if err == nil || !strings.Contains(err.Error(), "expected PDF content") {
		t.Fatalf("expected PDF content-type rejection, got %v", err)
	}
}

func TestDownloadFileAcceptsReadablePDF(t *testing.T) {
	pdf := []byte("%PDF-1.4\n1 0 obj\n<<>>\nendobj\ntrailer\n<<>>\n%%EOF\n")
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/pdf")
		_, _ = w.Write(pdf)
	}))
	defer server.Close()

	output := filepath.Join(t.TempDir(), "paper.pdf")
	if err := downloadFile(server.URL+"/paper.pdf", output); err != nil {
		t.Fatalf("expected PDF download to pass, got %v", err)
	}
	if info, err := os.Stat(output); err != nil || info.Size() == 0 {
		t.Fatalf("expected non-empty output, info=%v err=%v", info, err)
	}
}

func TestOpenAIModelAndReasoningDefaults(t *testing.T) {
	t.Setenv("OPENAI_MODEL", "")
	t.Setenv("OPENAI_REASONING_EFFORT", "")
	t.Setenv("OPENAI_FORCE_REASONING_EFFORT", "")
	t.Setenv("OPENAI_HIGH_RISK_REASONING_EFFORT", "")

	if defaultModel != "gpt-5.5" {
		t.Fatalf("expected gpt-5.5 default model, got %q", defaultModel)
	}
	if got := planningReasoningEffort(commandInput{Prompt: "search for a public paper"}); got != "medium" {
		t.Fatalf("expected normal planner reasoning medium, got %q", got)
	}
	if got := planningReasoningEffort(commandInput{Prompt: "query this bank statement for highest transactions"}); got != "high" {
		t.Fatalf("expected high reasoning for financial/PDF query prompt, got %q", got)
	}
	if got := planningReasoningEffort(commandInput{Prompt: "search public web", RiskOverride: "high"}); got != "high" {
		t.Fatalf("expected high reasoning for high risk override, got %q", got)
	}
	if got := pdfQueryReasoningEffort("show OpenAI charges"); got != "high" {
		t.Fatalf("expected high reasoning for PDF charge query, got %q", got)
	}
	if got := markdownReasoningEffort(); got != "low" {
		t.Fatalf("expected low reasoning for markdown synthesis, got %q", got)
	}
}

func TestOpenAIReasoningEnvOverride(t *testing.T) {
	t.Setenv("OPENAI_REASONING_EFFORT", "xhigh")
	t.Setenv("OPENAI_HIGH_RISK_REASONING_EFFORT", "medium")
	t.Setenv("OPENAI_FORCE_REASONING_EFFORT", "")

	if got := planningReasoningEffort(commandInput{Prompt: "search a public paper"}); got != "xhigh" {
		t.Fatalf("expected OPENAI_REASONING_EFFORT to set the normal baseline, got %q", got)
	}
	if got := planningReasoningEffort(commandInput{Prompt: "email the bank statement"}); got != "xhigh" {
		t.Fatalf("expected high-risk reasoning not to downgrade xhigh baseline, got %q", got)
	}

	t.Setenv("OPENAI_REASONING_EFFORT", "low")
	if got := planningReasoningEffort(commandInput{Prompt: "email the bank statement"}); got != "medium" {
		t.Fatalf("expected high-risk override to lift low baseline, got %q", got)
	}

	t.Setenv("OPENAI_FORCE_REASONING_EFFORT", "low")
	if got := planningReasoningEffort(commandInput{Prompt: "email the bank statement"}); got != "low" {
		t.Fatalf("expected explicit force override to win, got %q", got)
	}
}

func TestEnsureManagedPathRejectsOutsideRoots(t *testing.T) {
	input := commandInput{
		OutputRoot:    "/tmp/auc-output",
		WorkspaceRoot: "/tmp/auc-workspace",
	}
	if err := ensureManagedPath(input, "/etc/passwd"); err == nil {
		t.Fatal("expected outside path to be rejected")
	}
}

func TestNormalizePlanDefaultsClarificationForMissingSlots(t *testing.T) {
	p := normalizePlan("convert and email it", &plan{
		Confidence:   0.92,
		MissingSlots: []string{"recipientEmail"},
	})
	if p.Status != "needs_clarification" {
		t.Fatalf("expected needs_clarification, got %q", p.Status)
	}
}

func TestCanonicalizePlanNormalizesToolArgumentAliases(t *testing.T) {
	root := t.TempDir()
	input := commandInput{
		Prompt:        "download paper convert to docx and email it",
		OutputRoot:    root,
		WorkspaceRoot: filepath.Join(root, "workspace"),
	}
	pdf := filepath.Join(root, "paper.pdf")
	docx := filepath.Join(root, "paper.docx")
	p := canonicalizePlan(input, normalizePlan(input.Prompt, &plan{
		Status:     "ready",
		Confidence: 0.9,
		Steps: []step{
			{
				ID:   "download",
				Tool: "web.download",
				Args: map[string]any{
					"url":        "https://example.com/paper.pdf",
					"outputPath": pdf,
				},
			},
			{
				ID:   "verify_pdf",
				Tool: "document.verifyPdf",
				Args: map[string]any{"inputPath": pdf},
			},
			{
				ID:   "convert",
				Tool: "document.convertPdfToDocx",
				Args: map[string]any{
					"path":       pdf,
					"outputPath": docx,
				},
			},
			{
				ID:   "verify_docx",
				Tool: "file.verifyNonEmpty",
				Args: map[string]any{"outputPath": docx},
			},
			{
				ID:   "draft",
				Tool: "mail.composeDraft",
				Args: map[string]any{"to": "kinjal@example.com"},
			},
		},
	}))

	if p.Status != "ready" {
		t.Fatalf("expected ready plan after canonicalization, got %s with missing %#v", p.Status, p.MissingSlots)
	}
	if got := p.Steps[1].Args["path"]; got != pdf {
		t.Fatalf("expected verify path alias to canonicalize, got %#v", got)
	}
	if got := p.Steps[2].Args["inputPath"]; got != pdf {
		t.Fatalf("expected convert input path to canonicalize, got %#v", got)
	}
	attachments := stringSlice(p.Steps[4].Args["attachments"])
	if len(attachments) != 1 || attachments[0] != docx {
		t.Fatalf("expected draft attachment to be inferred from last DOCX, got %#v", attachments)
	}
}

func TestCanonicalizePlanInfersPathsFromPreviousSteps(t *testing.T) {
	root := t.TempDir()
	input := commandInput{
		Prompt:        "download paper convert to docx",
		OutputRoot:    root,
		WorkspaceRoot: filepath.Join(root, "workspace"),
	}
	p := canonicalizePlan(input, normalizePlan(input.Prompt, &plan{
		Status:     "ready",
		Confidence: 0.9,
		Steps: []step{
			{
				ID:   "download",
				Tool: "web.download",
				Args: map[string]any{"url": "https://arxiv.org/pdf/1706.03762"},
			},
			{
				ID:   "verify",
				Tool: "document.verifyPdf",
				Args: map[string]any{},
			},
			{
				ID:   "convert",
				Tool: "document.convertPdfToDocx",
				Args: map[string]any{},
			},
		},
	}))

	if p.Status != "ready" {
		t.Fatalf("expected inferred plan to stay ready, got %s with missing %#v", p.Status, p.MissingSlots)
	}
	download := optionalString(p.Steps[0], "outputPath", "")
	if download == "" || filepath.Ext(download) != ".pdf" {
		t.Fatalf("expected default PDF download path, got %q", download)
	}
	if got := optionalString(p.Steps[1], "path", ""); got != download {
		t.Fatalf("expected verify to use previous PDF %q, got %q", download, got)
	}
	if got := optionalString(p.Steps[2], "inputPath", ""); got != download {
		t.Fatalf("expected convert to use previous PDF %q, got %q", download, got)
	}
	if got := optionalString(p.Steps[2], "outputPath", ""); filepath.Ext(got) != ".docx" {
		t.Fatalf("expected inferred DOCX output, got %q", got)
	}
}

func TestCanonicalizePlanUsesRecentContextForThisFileSummary(t *testing.T) {
	root := t.TempDir()
	file := filepath.Join(root, "statement.pdf")
	input := commandInput{
		Prompt:        "what is this file?",
		OutputRoot:    filepath.Join(root, "out"),
		WorkspaceRoot: filepath.Join(root, "workspace"),
		RecentContext: []contextItem{{
			ID:               "file:" + file,
			Kind:             "file",
			Label:            "statement.pdf",
			Value:            file,
			Path:             strPtr(file),
			Source:           "opened by auc",
			Confidence:       1,
			SupportedActions: []string{"summarize", "query"},
		}},
	}

	p := canonicalizePlan(input, normalizePlan(input.Prompt, &plan{Confidence: 0.2}))

	if p.Status != "ready" {
		t.Fatalf("expected ready recent-context plan, got %s missing=%v", p.Status, p.MissingSlots)
	}
	if got := toolsOf(p.Steps); !reflect.DeepEqual(got, []string{"context.resolveReference", "document.extractText", "document.summarize", "answer.respond"}) {
		t.Fatalf("unexpected tools: %#v", got)
	}
}

func TestCanonicalizePlanUsesActiveContextWhenRecentFilesCompete(t *testing.T) {
	root := t.TempDir()
	active := filepath.Join(root, "northstar.pdf")
	other := filepath.Join(root, "other.pdf")
	input := commandInput{
		Prompt:          "what is this file?",
		OutputRoot:      filepath.Join(root, "out"),
		WorkspaceRoot:   filepath.Join(root, "workspace"),
		ActiveContextID: "active_file",
		RecentContext: []contextItem{
			{
				ID:       "active_file",
				Kind:     "file",
				Label:    "northstar.pdf",
				Value:    active,
				Path:     strPtr(active),
				Source:   "opened by auc",
				IsActive: true,
			},
			{
				ID:     "other_file",
				Kind:   "file",
				Label:  "other.pdf",
				Value:  other,
				Path:   strPtr(other),
				Source: "latest file from Downloads",
			},
		},
	}
	p := canonicalizePlan(input, normalizePlan(input.Prompt, &plan{
		Status:       "needs_clarification",
		Confidence:   0.68,
		MissingSlots: []string{`ambiguous context reference "this file"; candidates: northstar.pdf, other.pdf`},
		UserMessage:  "Choose the next step",
		Steps: []step{
			{ID: "resolve_this_file", Tool: "context.resolveReference", Args: map[string]any{"reference": "this file", "kind": "file"}},
			{ID: "summarize", Tool: "document.summarize", Args: map[string]any{"inputPath": "resolved file from previous step", "query": "what is this file?"}},
			{ID: "respond", Tool: "answer.respond", Args: map[string]any{}},
		},
	}))

	if p.Status != "ready" {
		t.Fatalf("expected active context to repair ambiguity, got status=%s missing=%#v clarification=%#v", p.Status, p.MissingSlots, p.Clarification)
	}
	if p.Clarification != nil {
		t.Fatalf("did not expect clarification with active file, got %#v", p.Clarification)
	}
	resolved, err := resolveContextReference(input, "this file", "file")
	if err != nil {
		t.Fatalf("expected active context to resolve, got %v", err)
	}
	if resolved.ID != "active_file" {
		t.Fatalf("expected active file, got %#v", resolved)
	}
}

func TestCanonicalizePlanClarifiesAmbiguousHighestVendorMetric(t *testing.T) {
	root := t.TempDir()
	file := filepath.Join(root, "statement.pdf")
	input := commandInput{
		Prompt:        "get the highest vendor",
		OutputRoot:    filepath.Join(root, "out"),
		WorkspaceRoot: filepath.Join(root, "workspace"),
		RecentContext: []contextItem{{
			ID:         "file:" + file,
			Kind:       "file",
			Label:      "statement.pdf",
			Value:      file,
			Path:       strPtr(file),
			Source:     "opened by auc",
			Confidence: 1,
		}},
	}

	p := canonicalizePlan(input, normalizePlan(input.Prompt, &plan{Confidence: 0.3}))

	if p.Status != "needs_clarification" {
		t.Fatalf("expected clarification, got %s", p.Status)
	}
	if p.Clarification == nil || len(p.Clarification.Options) != 3 {
		t.Fatalf("expected metric options, got %#v", p.Clarification)
	}
	if p.Clarification.RecommendedOptionID == nil || *p.Clarification.RecommendedOptionID != "count" {
		t.Fatalf("expected count recommendation, got %#v", p.Clarification.RecommendedOptionID)
	}
}

func TestCanonicalizePlanSavesRecentQueryResultAsCSV(t *testing.T) {
	root := t.TempDir()
	result := filepath.Join(root, "answer.json")
	input := commandInput{
		Prompt:        "save those transactions as CSV",
		OutputRoot:    filepath.Join(root, "out"),
		WorkspaceRoot: filepath.Join(root, "workspace"),
		RecentContext: []contextItem{{
			ID:               "queryResult:" + result,
			Kind:             "queryResult",
			Label:            "highest vendor result",
			Value:            result,
			Path:             strPtr(result),
			Source:           "answer from statement",
			Confidence:       0.9,
			SupportedActions: []string{"saveCSV"},
		}},
	}

	p := canonicalizePlan(input, normalizePlan(input.Prompt, &plan{Confidence: 0.2}))

	if p.Status != "ready" {
		t.Fatalf("expected ready CSV plan, got %s missing=%v", p.Status, p.MissingSlots)
	}
	if got := toolsOf(p.Steps); !reflect.DeepEqual(got, []string{"context.resolveReference", "artifact.writeCsv", "file.verifyNonEmpty"}) {
		t.Fatalf("unexpected tools: %#v", got)
	}
	if got := optionalString(p.Steps[1], "inputPath", ""); got != result {
		t.Fatalf("expected recent query result input, got %q", got)
	}
}

func TestCanonicalizePlanSavesImportantRowsFromActiveFileAsCSV(t *testing.T) {
	root := t.TempDir()
	file := filepath.Join(root, "Downloads", "latest.csv")
	input := commandInput{
		Prompt:          "save the important rows as CSV",
		OutputRoot:      filepath.Join(root, "out"),
		WorkspaceRoot:   filepath.Join(root, "workspace"),
		ActiveContextID: "active_file",
		RecentContext: []contextItem{{
			ID:         "active_file",
			Kind:       "file",
			Label:      "latest.csv",
			Value:      file,
			Path:       strPtr(file),
			Source:     "opened by auc",
			IsActive:   true,
			Confidence: 1,
		}},
	}

	p := canonicalizePlan(input, normalizePlan(input.Prompt, &plan{Confidence: 0.2}))

	if p.Status != "ready" {
		t.Fatalf("expected ready CSV follow-up plan, got %s missing=%v", p.Status, p.MissingSlots)
	}
	want := []string{"context.resolveReference", "document.extractText", "data.inferTable", "artifact.writeCsv", "file.verifyExists", "file.verifyNonEmpty"}
	if got := toolsOf(p.Steps); !reflect.DeepEqual(got, want) {
		t.Fatalf("unexpected tools: %#v", got)
	}
	if got := optionalString(p.Steps[3], "outputPath", ""); got != filepath.Join(root, "out", "important_rows.csv") {
		t.Fatalf("expected important_rows.csv output, got %q", got)
	}
}

func TestExecuteImportantRowsFromActiveCSVEndToEnd(t *testing.T) {
	root := t.TempDir()
	downloads := filepath.Join(root, "Downloads")
	outputRoot := filepath.Join(root, "out")
	workspaceRoot := filepath.Join(root, "workspace")
	if err := os.MkdirAll(downloads, 0o755); err != nil {
		t.Fatal(err)
	}
	file := filepath.Join(downloads, "latest.csv")
	if err := os.WriteFile(file, []byte("name,amount,status\nOpenAI,42,important\nCoffee,8,normal\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	input := commandInput{
		Prompt:           "save the important rows as CSV",
		OutputRoot:       outputRoot,
		WorkspaceRoot:    workspaceRoot,
		AllowedReadRoots: []string{downloads},
		ActiveContextID:  "active_file",
		RecentContext: []contextItem{{
			ID:         "active_file",
			Kind:       "file",
			Label:      "latest.csv",
			Value:      file,
			Path:       strPtr(file),
			Source:     "opened by auc",
			IsActive:   true,
			Confidence: 1,
		}},
	}
	p := canonicalizePlan(input, normalizePlan(input.Prompt, &plan{Confidence: 0.2}))

	if err := executePlan(input, *p); err != nil {
		t.Fatalf("expected important rows CSV flow to execute: %v", err)
	}
	output := filepath.Join(outputRoot, "important_rows.csv")
	data, err := os.ReadFile(output)
	if err != nil {
		t.Fatalf("expected CSV output at %s: %v", output, err)
	}
	if got := string(data); !strings.Contains(got, "OpenAI") || !strings.Contains(got, "amount") {
		t.Fatalf("unexpected CSV output: %s", got)
	}
}

func TestCanonicalizePlanRevealsRecentSavedArtifact(t *testing.T) {
	root := t.TempDir()
	artifact := filepath.Join(root, "out", "important_rows.csv")
	input := commandInput{
		Prompt:        "show me where you saved it",
		OutputRoot:    filepath.Join(root, "out"),
		WorkspaceRoot: filepath.Join(root, "workspace"),
		RecentContext: []contextItem{{
			ID:         "artifact:" + artifact,
			Kind:       "artifact",
			Label:      "important_rows.csv",
			Value:      artifact,
			Path:       strPtr(artifact),
			Source:     "CSV generated from recent records",
			Confidence: 1,
		}},
	}

	p := canonicalizePlan(input, normalizePlan(input.Prompt, &plan{Confidence: 0.2}))

	if p.Status != "ready" {
		t.Fatalf("expected ready reveal plan, got %s missing=%v", p.Status, p.MissingSlots)
	}
	if got := toolsOf(p.Steps); !reflect.DeepEqual(got, []string{"context.resolveReference", "file.open", "answer.respond"}) {
		t.Fatalf("unexpected tools: %#v", got)
	}
	if got := optionalString(p.Steps[1], "inputPath", ""); got != artifact {
		t.Fatalf("expected artifact path, got %q", got)
	}
}

func TestCanonicalizePlanClarifiesUnfillableRequiredArgs(t *testing.T) {
	p := canonicalizePlan(commandInput{
		Prompt:        "download the thing",
		OutputRoot:    "/tmp/auc-output",
		WorkspaceRoot: "/tmp/auc-workspace",
	}, normalizePlan("download the thing", &plan{
		Status:     "ready",
		Confidence: 0.9,
		Steps: []step{{
			ID:   "download",
			Tool: "web.download",
			Args: map[string]any{},
		}},
	}))

	if p.Status != "needs_clarification" {
		t.Fatalf("expected needs_clarification, got %s", p.Status)
	}
	if len(p.MissingSlots) != 1 || p.MissingSlots[0] != "web.download.url" {
		t.Fatalf("unexpected missing slots: %#v", p.MissingSlots)
	}
}

func TestCanonicalizePDFQueryPlanInfersImportExtractAndQueryPaths(t *testing.T) {
	root := t.TempDir()
	source := filepath.Join(root, "incoming", "statement.pdf")
	input := commandInput{
		Prompt:        "query " + source + " for OpenAI charges",
		OutputRoot:    filepath.Join(root, "out"),
		WorkspaceRoot: filepath.Join(root, "work"),
	}
	p := canonicalizePlan(input, normalizePlan(input.Prompt, &plan{
		Status:     "ready",
		Confidence: 0.9,
		Steps: []step{
			{ID: "import", Tool: "file.importLocal", Args: map[string]any{"sourcePath": source}},
			{ID: "extract", Tool: "document.extractPdfText", Args: map[string]any{}},
			{ID: "query", Tool: "document.queryPdfText", Args: map[string]any{"query": "OpenAI charges"}},
			{ID: "csv", Tool: "artifact.writeCsv", Args: map[string]any{}},
		},
	}))

	if p.Status != "ready" {
		t.Fatalf("expected ready plan, got %s missing %#v", p.Status, p.MissingSlots)
	}
	imported := optionalString(p.Steps[0], "outputPath", "")
	if imported == "" || filepath.Dir(imported) != input.WorkspaceRoot {
		t.Fatalf("expected import output under workspace, got %q", imported)
	}
	if got := optionalString(p.Steps[1], "inputPath", ""); got != imported {
		t.Fatalf("expected extract input to use imported PDF %q, got %q", imported, got)
	}
	textPath := optionalString(p.Steps[1], "outputPath", "")
	if got := optionalString(p.Steps[2], "inputPath", ""); got != textPath {
		t.Fatalf("expected query input to use extracted text %q, got %q", textPath, got)
	}
	if got := optionalString(p.Steps[3], "outputPath", ""); filepath.Ext(got) != ".csv" {
		t.Fatalf("expected default CSV output, got %q", got)
	}
}

func TestCanonicalizePDFQueryPrefersExtractedTextOverPDFInput(t *testing.T) {
	root := t.TempDir()
	input := commandInput{
		Prompt:        "query statement PDF for vendor id",
		OutputRoot:    filepath.Join(root, "out"),
		WorkspaceRoot: filepath.Join(root, "work"),
	}
	pdf := filepath.Join(input.WorkspaceRoot, "statement.pdf")
	text := filepath.Join(input.OutputRoot, "statement.pdftext.json")
	p := canonicalizePlan(input, normalizePlan(input.Prompt, &plan{
		Status:     "ready",
		Confidence: 0.9,
		Steps: []step{
			{ID: "extract", Tool: "document.extractPdfText", Args: map[string]any{"inputPath": pdf, "outputPath": text}},
			{ID: "query", Tool: "document.queryPdfText", Args: map[string]any{"inputPath": pdf, "query": "vendor id"}},
		},
	}))

	if p.Status != "ready" {
		t.Fatalf("expected ready plan, got %s missing %#v", p.Status, p.MissingSlots)
	}
	if got := optionalString(p.Steps[1], "inputPath", ""); got != text {
		t.Fatalf("expected query to use extracted text %q, got %q", text, got)
	}
}

func TestCanonicalizeExtractionCacheDoesNotUseTextExtension(t *testing.T) {
	root := t.TempDir()
	input := commandInput{
		Prompt:        "extract the statement text",
		OutputRoot:    filepath.Join(root, "out"),
		WorkspaceRoot: filepath.Join(root, "work"),
	}
	pdf := filepath.Join(input.WorkspaceRoot, "statement.pdf")

	p := canonicalizePlan(input, normalizePlan(input.Prompt, &plan{
		Status:     "ready",
		Confidence: 0.9,
		Steps: []step{
			{
				ID:   "extract_pdf",
				Tool: "document.extractPdfText",
				Args: map[string]any{
					"inputPath":  pdf,
					"outputPath": filepath.Join(input.WorkspaceRoot, "statement.txt"),
				},
			},
			{
				ID:   "extract_text",
				Tool: "document.extractText",
				Args: map[string]any{
					"inputPath":  pdf,
					"outputPath": filepath.Join(input.WorkspaceRoot, "statement-summary.txt"),
				},
			},
		},
	}))

	if p.Status != "ready" {
		t.Fatalf("expected ready plan, got %s missing %#v", p.Status, p.MissingSlots)
	}
	if got := optionalString(p.Steps[0], "outputPath", ""); !strings.HasSuffix(got, ".pdftext.json") {
		t.Fatalf("expected PDF extraction cache to use .pdftext.json, got %q", got)
	}
	if got := optionalString(p.Steps[1], "outputPath", ""); !strings.HasSuffix(got, ".text.json") {
		t.Fatalf("expected generic extraction cache to use .text.json, got %q", got)
	}
}

func TestExecutePDFQueryPlanWritesCSVFromFakeQueryResult(t *testing.T) {
	root := t.TempDir()
	sourceDir := filepath.Join(root, "incoming")
	if err := os.MkdirAll(sourceDir, 0o755); err != nil {
		t.Fatal(err)
	}
	source := filepath.Join(sourceDir, "statement.pdf")
	if err := writeTextPDF(source, "OPENAI API USAGE JAN15 TXN-Q52MM $48.42"); err != nil {
		t.Fatal(err)
	}
	fakeResult := filepath.Join(root, "fake-result.json")
	if err := os.WriteFile(fakeResult, []byte(`{
  "answer": "Found one OpenAI API charge for $48.42.",
  "records": [
    {"date":"01/15/2026","description":"OPENAI API USAGE JAN15","vendor":"OPENAI API","txn_id":"TXN-Q52MM","debit":"$48.42","credit":"","balance":"$509,920.01","page":2,"raw_text":"01/15/2026 OPENAI API USAGE JAN15 OPENAI API TXN-Q52MM $48.42 $509,920.01"}
  ],
  "totals": [{"label":"OpenAI API debits","value":"$48.42"}],
  "confidence": 0.91,
  "notes": []
}`), 0o644); err != nil {
		t.Fatal(err)
	}
	t.Setenv("AUC_PDF_QUERY_FAKE_RESPONSE", fakeResult)

	input := commandInput{
		Prompt:           "query " + source + " for OpenAI charges and save as csv",
		OutputRoot:       filepath.Join(root, "out"),
		WorkspaceRoot:    filepath.Join(root, "work"),
		AllowedReadRoots: []string{sourceDir},
	}
	csvPath := filepath.Join(input.OutputRoot, "openai.csv")
	p := plan{
		Status:     "ready",
		Confidence: 0.9,
		Steps: []step{
			{ID: "import", Tool: "file.importLocal", Args: map[string]any{"sourcePath": source}},
			{ID: "verify", Tool: "document.verifyPdf", Args: map[string]any{}},
			{ID: "extract", Tool: "document.extractPdfText", Args: map[string]any{}},
			{ID: "query", Tool: "document.queryPdfText", Args: map[string]any{"query": "OpenAI charges"}},
			{ID: "csv", Tool: "artifact.writeCsv", Args: map[string]any{"outputPath": csvPath}},
		},
	}

	if err := executePlan(input, p); err != nil {
		t.Fatalf("expected PDF query plan to execute, got %v", err)
	}
	data, err := os.ReadFile(csvPath)
	if err != nil {
		t.Fatalf("expected CSV output: %v", err)
	}
	if !strings.Contains(string(data), "OPENAI API USAGE JAN15") || !strings.Contains(string(data), "$48.42") {
		t.Fatalf("unexpected CSV output: %s", string(data))
	}
}

func TestQueryPDFTextAutoExtractsWhenGivenPDFPath(t *testing.T) {
	root := t.TempDir()
	input := commandInput{
		Prompt:        "get highest transacting vendor id",
		OutputRoot:    filepath.Join(root, "out"),
		WorkspaceRoot: filepath.Join(root, "work"),
	}
	pdf := filepath.Join(input.WorkspaceRoot, "statement.pdf")
	if err := writeTextPDF(pdf, "OPENAI API TXN-1 $10\nOPENAI API TXN-2 $30"); err != nil {
		t.Fatal(err)
	}
	fakeResult := filepath.Join(root, "fake-result.json")
	if err := os.WriteFile(fakeResult, []byte(`{
  "answer": "OPENAI API has the highest transaction count.",
  "records": [
    {"date":"","description":"OPENAI API TXN-1","vendor":"OPENAI API","txn_id":"TXN-1","debit":"$10","credit":"","balance":"","page":1,"raw_text":"OPENAI API TXN-1 $10"},
    {"date":"","description":"OPENAI API TXN-2","vendor":"OPENAI API","txn_id":"TXN-2","debit":"$30","credit":"","balance":"","page":1,"raw_text":"OPENAI API TXN-2 $30"}
  ],
  "totals": [{"label":"OPENAI API transaction count","value":"2"}],
  "confidence": 0.91,
  "notes": []
}`), 0o644); err != nil {
		t.Fatal(err)
	}
	t.Setenv("AUC_PDF_QUERY_FAKE_RESPONSE", fakeResult)

	artifacts, err := executeStep(input, step{
		Tool: "document.queryPdfText",
		Args: map[string]any{"inputPath": pdf, "query": "vendor id with highest transaction count"},
	}, &executionState{})
	if err != nil {
		t.Fatalf("expected query step to auto-extract PDF input, got %v", err)
	}
	if len(artifacts) != 1 || filepath.Ext(artifacts[0]) != ".json" {
		t.Fatalf("expected extracted JSON artifact, got %#v", artifacts)
	}
	if _, err := os.Stat(artifacts[0]); err != nil {
		t.Fatalf("expected auto-extracted text artifact: %v", err)
	}
}

func TestImportLocalAllowsNamedPDFUnderAllowedReadRoot(t *testing.T) {
	root := t.TempDir()
	downloads := filepath.Join(root, "Downloads")
	if err := os.MkdirAll(downloads, 0o755); err != nil {
		t.Fatal(err)
	}
	source := filepath.Join(downloads, "northstar_rho_style_sample_bank_statement.pdf")
	if err := writeTextPDF(source, "Vendor TXN rows"); err != nil {
		t.Fatal(err)
	}
	input := commandInput{
		Prompt:           "check northstar_rho_style_sample_bank_statement in Downloads",
		OutputRoot:       filepath.Join(root, "out"),
		WorkspaceRoot:    filepath.Join(root, "work"),
		AllowedReadRoots: []string{downloads},
	}
	output := filepath.Join(input.WorkspaceRoot, "statement.pdf")

	if err := importLocalFile(input, source, output); err != nil {
		t.Fatalf("expected named Downloads PDF import to pass, got %v", err)
	}
	if _, err := os.Stat(output); err != nil {
		t.Fatalf("expected imported output: %v", err)
	}
}

func TestCanonicalizeImportInfersNamedDownloadsPDFSource(t *testing.T) {
	root := t.TempDir()
	downloads := filepath.Join(root, "Downloads")
	if err := os.MkdirAll(downloads, 0o755); err != nil {
		t.Fatal(err)
	}
	source := filepath.Join(downloads, "northstar_rho_style_sample_bank_statement.pdf")
	if err := writeTextPDF(source, "Vendor rows"); err != nil {
		t.Fatal(err)
	}
	input := commandInput{
		Prompt:           "check northstar_rho_style_sample_bank_statement in Downloads and get the vendor id with the highest transactions",
		OutputRoot:       filepath.Join(root, "out"),
		WorkspaceRoot:    filepath.Join(root, "work"),
		AllowedReadRoots: []string{downloads},
	}
	p := canonicalizePlan(input, normalizePlan(input.Prompt, &plan{
		Status:     "ready",
		Confidence: 0.72,
		Steps: []step{
			{ID: "import", Tool: "file.importLocal", Args: map[string]any{}},
			{ID: "extract", Tool: "document.extractPdfText", Args: map[string]any{}},
			{ID: "query", Tool: "document.queryPdfText", Args: map[string]any{"query": "vendor id with highest transaction count"}},
		},
	}))

	if p.Status != "ready" {
		t.Fatalf("expected inferred local source to keep plan ready, got %s missing %#v", p.Status, p.MissingSlots)
	}
	if got := optionalString(p.Steps[0], "sourcePath", ""); got != source {
		t.Fatalf("expected sourcePath %q, got %q", source, got)
	}
	if got := optionalString(p.Steps[0], "outputPath", ""); filepath.Dir(got) != input.WorkspaceRoot {
		t.Fatalf("expected import output under workspace, got %q", got)
	}
}

func TestCanonicalizeImportResolvesRelativeNamedPDFSource(t *testing.T) {
	root := t.TempDir()
	downloads := filepath.Join(root, "Downloads")
	if err := os.MkdirAll(downloads, 0o755); err != nil {
		t.Fatal(err)
	}
	source := filepath.Join(downloads, "northstar_rho_style_sample_bank_statement.pdf")
	if err := writeTextPDF(source, "Vendor rows"); err != nil {
		t.Fatal(err)
	}
	input := commandInput{
		Prompt:           "check northstar_rho_style_sample_bank_statement in Downloads",
		OutputRoot:       filepath.Join(root, "out"),
		WorkspaceRoot:    filepath.Join(root, "work"),
		AllowedReadRoots: []string{downloads},
	}
	p := canonicalizePlan(input, normalizePlan(input.Prompt, &plan{
		Status:     "ready",
		Confidence: 0.72,
		Steps: []step{{
			ID:   "import",
			Tool: "file.importLocal",
			Args: map[string]any{"sourcePath": "northstar_rho_style_sample_bank_statement"},
		}},
	}))

	if p.Status != "ready" {
		t.Fatalf("expected relative local source to keep plan ready, got %s missing %#v", p.Status, p.MissingSlots)
	}
	if got := optionalString(p.Steps[0], "sourcePath", ""); got != source {
		t.Fatalf("expected sourcePath %q, got %q", source, got)
	}
}

func TestCanonicalizeImportSearchesAllowedRootForPartialPDFName(t *testing.T) {
	root := t.TempDir()
	downloads := filepath.Join(root, "Downloads")
	if err := os.MkdirAll(downloads, 0o755); err != nil {
		t.Fatal(err)
	}
	source := filepath.Join(downloads, "northstar_rho_style_sample_bank_statement.pdf")
	if err := writeTextPDF(source, "Vendor rows"); err != nil {
		t.Fatal(err)
	}
	copyFile := filepath.Join(downloads, "northstar_rho_style_sample_bank_statement-1.pdf")
	if err := writeTextPDF(copyFile, "Vendor rows copy"); err != nil {
		t.Fatal(err)
	}
	input := commandInput{
		Prompt:           "check northstar in Downloads and get the vendor with the highest transactions",
		OutputRoot:       filepath.Join(root, "out"),
		WorkspaceRoot:    filepath.Join(root, "work"),
		AllowedReadRoots: []string{downloads},
	}
	p := canonicalizePlan(input, normalizePlan(input.Prompt, &plan{
		Status:      "ready",
		Confidence:  0.78,
		UserMessage: "I’ll check " + filepath.Join(downloads, "northstar.pdf") + " and identify the vendor.",
		Steps: []step{{
			ID:   "import",
			Tool: "file.importLocal",
			Args: map[string]any{
				"sourcePath": filepath.Join(downloads, "northstar.pdf"),
				"outputPath": filepath.Join(input.WorkspaceRoot, "northstar.pdf"),
			},
		}},
	}))

	if p.Status != "ready" {
		t.Fatalf("expected fuzzy local search to keep plan ready, got %s missing %#v", p.Status, p.MissingSlots)
	}
	if got := optionalString(p.Steps[0], "sourcePath", ""); got != source {
		t.Fatalf("expected fuzzy sourcePath %q, got %q", source, got)
	}
	if got := optionalString(p.Steps[0], "outputPath", ""); filepath.Base(got) != filepath.Base(source) {
		t.Fatalf("expected workspace output to use resolved source filename, got %q", got)
	}
	if strings.Contains(p.UserMessage, "northstar.pdf") || !strings.Contains(p.UserMessage, source) {
		t.Fatalf("expected user message to use resolved source path, got %q", p.UserMessage)
	}
}

func TestCanonicalizeSynthesizesLocalPDFQueryWhenPlannerAsksForFilename(t *testing.T) {
	root := t.TempDir()
	downloads := filepath.Join(root, "Downloads")
	if err := os.MkdirAll(downloads, 0o755); err != nil {
		t.Fatal(err)
	}
	source := filepath.Join(downloads, "northstar_rho_style_sample_bank_statement.pdf")
	if err := writeTextPDF(source, "Vendor rows"); err != nil {
		t.Fatal(err)
	}
	input := commandInput{
		Prompt:           "can you check northstar in Downloads and get the vendor with the highest transactions",
		OutputRoot:       filepath.Join(root, "out"),
		WorkspaceRoot:    filepath.Join(root, "work"),
		AllowedReadRoots: []string{downloads},
	}
	p := canonicalizePlan(input, normalizePlan(input.Prompt, &plan{
		Status:       "needs_clarification",
		Confidence:   0.42,
		MissingSlots: []string{"Exact filename or file type/extension for the Northstar file in Downloads, e.g. northstar.pdf"},
		UserMessage:  "I need the exact Northstar file name or extension in Downloads before I can check it. Is it something like northstar.pdf?",
		Steps:        []step{},
	}))

	if p.Status != "ready" {
		t.Fatalf("expected local PDF query fallback to make plan ready, got %s missing %#v", p.Status, p.MissingSlots)
	}
	if len(p.Steps) != 4 {
		t.Fatalf("expected synthesized import/verify/extract/query steps, got %#v", p.Steps)
	}
	if got := optionalString(p.Steps[0], "sourcePath", ""); got != source {
		t.Fatalf("expected sourcePath %q, got %q", source, got)
	}
	imported := optionalString(p.Steps[0], "outputPath", "")
	if filepath.Base(imported) != filepath.Base(source) {
		t.Fatalf("expected import output to use resolved source filename, got %q", imported)
	}
	if got := optionalString(p.Steps[1], "path", ""); got != imported {
		t.Fatalf("expected verify path to use imported PDF %q, got %q", imported, got)
	}
	textPath := optionalString(p.Steps[2], "outputPath", "")
	if got := optionalString(p.Steps[3], "inputPath", ""); got != textPath {
		t.Fatalf("expected query input to use extracted text %q, got %q", textPath, got)
	}
	if strings.Contains(p.UserMessage, "northstar.pdf") || !strings.Contains(p.UserMessage, source) {
		t.Fatalf("expected user message to use resolved source path, got %q", p.UserMessage)
	}
}

func TestCanonicalizeSynthesizesLatestFileOpenPlan(t *testing.T) {
	root := t.TempDir()
	downloads := filepath.Join(root, "Downloads")
	if err := os.MkdirAll(downloads, 0o755); err != nil {
		t.Fatal(err)
	}
	input := commandInput{
		Prompt:           "find the latest file in Downloads and open it",
		OutputRoot:       filepath.Join(root, "out"),
		WorkspaceRoot:    filepath.Join(root, "work"),
		AllowedReadRoots: []string{downloads},
	}
	p := canonicalizePlan(input, normalizePlan(input.Prompt, &plan{
		Status:      "needs_clarification",
		Confidence:  0.42,
		UserMessage: "Which file should I open?",
		Steps:       []step{},
	}))

	if p.Status != "ready" {
		t.Fatalf("expected latest-file prompt to synthesize ready plan, got %s missing %#v", p.Status, p.MissingSlots)
	}
	if got := p.Steps; len(got) != 2 || got[0].Tool != "file.findLatest" || got[1].Tool != "file.open" {
		t.Fatalf("unexpected steps: %#v", p.Steps)
	}
	if got := optionalString(p.Steps[0], "folderPath", ""); got != downloads {
		t.Fatalf("expected folderPath %q, got %q", downloads, got)
	}
	if got := optionalString(p.Steps[1], "inputPath", ""); !strings.Contains(got, "previous") {
		t.Fatalf("expected file.open to reference previous step, got %q", got)
	}
}

func TestCanonicalizeLatestPDFQuestionAnswersWithoutOpening(t *testing.T) {
	root := t.TempDir()
	downloads := filepath.Join(root, "Downloads")
	if err := os.MkdirAll(downloads, 0o755); err != nil {
		t.Fatal(err)
	}
	input := commandInput{
		Prompt:           "what's the latest pdf in Downloads?",
		OutputRoot:       filepath.Join(root, "out"),
		WorkspaceRoot:    filepath.Join(root, "work"),
		AllowedReadRoots: []string{downloads},
	}
	p := canonicalizePlan(input, normalizePlan(input.Prompt, &plan{Confidence: 0.30}))
	if p.Status != "ready" {
		t.Fatalf("expected ready answer plan, got %s missing=%#v", p.Status, p.MissingSlots)
	}
	if got := toolsOf(p.Steps); !reflect.DeepEqual(got, []string{"file.findLatest", "answer.respond"}) {
		t.Fatalf("expected answer-only latest plan, got %#v", got)
	}
	if got := optionalString(p.Steps[0], "extension", ""); got != ".pdf" {
		t.Fatalf("expected pdf extension hint, got %q", got)
	}
}

func TestCanonicalizeSynthesizesLatestOpenWithoutFileWord(t *testing.T) {
	root := t.TempDir()
	downloads := filepath.Join(root, "Downloads")
	if err := os.MkdirAll(downloads, 0o755); err != nil {
		t.Fatal(err)
	}
	input := commandInput{
		Prompt:           "open the latest in Downloads",
		OutputRoot:       filepath.Join(root, "out"),
		WorkspaceRoot:    filepath.Join(root, "work"),
		AllowedReadRoots: []string{downloads},
	}
	p := canonicalizePlan(input, normalizePlan(input.Prompt, &plan{
		Status:     "needs_clarification",
		Confidence: 0.42,
		Steps:      []step{},
	}))

	if p.Status != "ready" {
		t.Fatalf("expected latest-open prompt to synthesize ready plan, got %s missing %#v", p.Status, p.MissingSlots)
	}
	if got := p.Steps; len(got) != 2 || got[0].Tool != "file.findLatest" || got[1].Tool != "file.open" {
		t.Fatalf("expected latest-file open plan, got %#v", p.Steps)
	}
}

func TestCanonicalizeRepairsLatestOpenFolderPlan(t *testing.T) {
	root := t.TempDir()
	downloads := filepath.Join(root, "Downloads")
	if err := os.MkdirAll(downloads, 0o755); err != nil {
		t.Fatal(err)
	}
	input := commandInput{
		Prompt:           "open the latest in Downloads",
		OutputRoot:       filepath.Join(root, "out"),
		WorkspaceRoot:    filepath.Join(root, "work"),
		AllowedReadRoots: []string{downloads},
	}
	p := canonicalizePlan(input, normalizePlan(input.Prompt, &plan{
		Status:     "ready",
		Confidence: 0.90,
		Steps: []step{{
			ID:   "open_downloads",
			Tool: "file.open",
			Args: map[string]any{"inputPath": downloads},
		}},
	}))

	if got := p.Steps; len(got) != 2 || got[0].Tool != "file.findLatest" || got[1].Tool != "file.open" {
		t.Fatalf("expected folder-open plan to be repaired into latest-file open plan, got %#v", p.Steps)
	}
	if got := optionalString(p.Steps[0], "folderPath", ""); got != downloads {
		t.Fatalf("expected repaired folderPath %q, got %q", downloads, got)
	}
}

func TestCanonicalizeLatestFileWithNearbyPDFStillOpensNewest(t *testing.T) {
	root := t.TempDir()
	downloads := filepath.Join(root, "Downloads")
	if err := os.MkdirAll(downloads, 0o755); err != nil {
		t.Fatal(err)
	}
	pdf := filepath.Join(downloads, "northstar_rho_style_sample_bank_statement.pdf")
	latest := filepath.Join(downloads, "northstar_rho_style_sample_bank_statement.pdftext.json")
	if err := os.WriteFile(pdf, []byte("%PDF-1.4\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(latest, []byte("{}"), 0o644); err != nil {
		t.Fatal(err)
	}
	pdfTime := time.Unix(200, 0)
	latestTime := time.Unix(260, 0)
	if err := os.Chtimes(pdf, pdfTime, pdfTime); err != nil {
		t.Fatal(err)
	}
	if err := os.Chtimes(latest, latestTime, latestTime); err != nil {
		t.Fatal(err)
	}

	input := commandInput{
		Prompt:           "open the latest file in Downloads",
		OutputRoot:       filepath.Join(root, "out"),
		WorkspaceRoot:    filepath.Join(root, "work"),
		AllowedReadRoots: []string{downloads},
	}
	p := canonicalizePlan(input, normalizePlan(input.Prompt, &plan{
		Status:     "needs_clarification",
		Confidence: 0.42,
		Steps:      []step{},
	}))

	if p.Status != "ready" {
		t.Fatalf("expected ready latest-file plan, got %s missing=%#v steps=%#v", p.Status, p.MissingSlots, p.Steps)
	}
	if got := p.Steps; len(got) != 2 || got[0].Tool != "file.findLatest" || got[1].Tool != "file.open" {
		t.Fatalf("expected latest-file open plan, got %#v", p.Steps)
	}
	if p.Clarification != nil {
		t.Fatalf("did not expect clarification for explicit latest-file open request: %#v", p.Clarification)
	}
}

func TestExecuteLatestFileOpenUsesFileNotFolder(t *testing.T) {
	root := t.TempDir()
	downloads := filepath.Join(root, "Downloads")
	nested := filepath.Join(downloads, "nested")
	if err := os.MkdirAll(nested, 0o755); err != nil {
		t.Fatal(err)
	}
	older := filepath.Join(downloads, "older.txt")
	newer := filepath.Join(nested, "newer.txt")
	if err := os.WriteFile(older, []byte("old"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(newer, []byte("new"), 0o644); err != nil {
		t.Fatal(err)
	}
	oldTime := time.Unix(100, 0)
	newTime := time.Unix(200, 0)
	if err := os.Chtimes(older, oldTime, oldTime); err != nil {
		t.Fatal(err)
	}
	if err := os.Chtimes(newer, newTime, newTime); err != nil {
		t.Fatal(err)
	}

	latest, err := findLatestReadableFile(commandInput{AllowedReadRoots: []string{downloads}}, downloads)
	if err != nil {
		t.Fatalf("expected latest file lookup to pass: %v", err)
	}
	if latest != newer {
		t.Fatalf("expected newest file %q, got %q", newer, latest)
	}
	if info, err := os.Stat(latest); err != nil || info.IsDir() {
		t.Fatalf("expected latest lookup to return a file, got info=%#v err=%v", info, err)
	}
}

func TestCanonicalizeSynthesizesLatestFileToStructuredCSVPlan(t *testing.T) {
	root := t.TempDir()
	downloads := filepath.Join(root, "Downloads")
	if err := os.MkdirAll(downloads, 0o755); err != nil {
		t.Fatal(err)
	}
	input := commandInput{
		Prompt:           "Find the latest file in Downloads and convert it into a structured CSV, inferring the structure from the file contents.",
		OutputRoot:       filepath.Join(root, "out"),
		WorkspaceRoot:    filepath.Join(root, "work"),
		AllowedReadRoots: []string{downloads},
	}
	p := canonicalizePlan(input, normalizePlan(input.Prompt, &plan{
		Status:     "ready",
		Confidence: 0.73,
		Steps: []step{
			{ID: "find_latest", Tool: "file.findLatest", Args: map[string]any{"folderPath": downloads}},
			{ID: "open_latest", Tool: "file.open", Args: map[string]any{"inputPath": "latest file from previous step"}},
			{ID: "bad_csv", Tool: "artifact.writeCsv", Args: map[string]any{"body": "infer rows"}},
		},
	}))

	if p.Status != "ready" {
		t.Fatalf("expected ready generic CSV plan, got %s missing=%#v", p.Status, p.MissingSlots)
	}
	want := []string{"file.findLatest", "file.inspect", "document.extractText", "data.inferTable", "artifact.writeCsv", "file.verifyExists", "file.verifyNonEmpty"}
	if got := toolsOf(p.Steps); !reflect.DeepEqual(got, want) {
		t.Fatalf("expected generic table CSV flow %#v, got %#v", want, got)
	}
}

func TestExecuteLatestCSVToStructuredCSV(t *testing.T) {
	root := t.TempDir()
	downloads := filepath.Join(root, "Downloads")
	outputRoot := filepath.Join(root, "out")
	workspaceRoot := filepath.Join(root, "work")
	if err := os.MkdirAll(downloads, 0o755); err != nil {
		t.Fatal(err)
	}
	source := filepath.Join(downloads, "latest.csv")
	if err := os.WriteFile(source, []byte("name,amount\nOpenAI,42\nAnthropic,17\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.Chtimes(source, time.Unix(200, 0), time.Unix(200, 0)); err != nil {
		t.Fatal(err)
	}
	output := filepath.Join(outputRoot, "latest_download_structured.csv")
	input := commandInput{
		Prompt:           "Find the latest file in Downloads and convert it into a structured CSV, inferring the structure from the file contents.",
		OutputRoot:       outputRoot,
		WorkspaceRoot:    workspaceRoot,
		AllowedReadRoots: []string{downloads},
	}
	p := canonicalizePlan(input, normalizePlan(input.Prompt, &plan{
		Status:     "needs_clarification",
		Confidence: 0.43,
		Steps:      []step{},
	}))
	if err := executePlan(input, *p); err != nil {
		t.Fatalf("expected latest CSV generic flow to execute: %v", err)
	}
	data, err := os.ReadFile(output)
	if err != nil {
		t.Fatalf("expected CSV output at %s: %v", output, err)
	}
	if got := string(data); !strings.Contains(got, "amount") || !strings.Contains(got, "OpenAI") {
		t.Fatalf("unexpected CSV output: %s", got)
	}
}

func TestArtifactWriteCsvWithoutTableFailsClearly(t *testing.T) {
	root := t.TempDir()
	input := commandInput{
		Prompt:        "write csv",
		OutputRoot:    filepath.Join(root, "out"),
		WorkspaceRoot: filepath.Join(root, "work"),
	}
	_, err := executeStep(input, step{
		Tool: "artifact.writeCsv",
		Args: map[string]any{"outputPath": filepath.Join(root, "out", "bad.csv")},
	}, &executionState{})
	if err == nil || !strings.Contains(err.Error(), "prior data.inferTable") {
		t.Fatalf("expected clear data.inferTable prerequisite error, got %v", err)
	}
}

func TestLatestSortUsesLocalLatestTimeBeforeModifiedTime(t *testing.T) {
	yesterday := fileSearchCandidate{
		Path:       "/Downloads/yesterday-edited.txt",
		Score:      1,
		ModifiedAt: time.Date(2026, 5, 6, 23, 0, 0, 0, time.UTC),
		LatestAt:   time.Date(2026, 5, 5, 10, 0, 0, 0, time.UTC),
	}
	today := fileSearchCandidate{
		Path:       "/Downloads/today-downloaded.txt",
		Score:      1,
		ModifiedAt: time.Date(2020, 1, 1, 12, 0, 0, 0, time.UTC),
		LatestAt:   time.Date(2026, 5, 6, 10, 0, 0, 0, time.UTC),
	}
	candidates := []fileSearchCandidate{yesterday, today}
	sortFileSearchCandidates(candidates)

	if candidates[0].Path != today.Path {
		t.Fatalf("expected local latest time to beat modified time, got %#v", candidates)
	}
}

func TestFileSearchResolvesPartialNameRecursively(t *testing.T) {
	root := t.TempDir()
	downloads := filepath.Join(root, "Downloads")
	nested := filepath.Join(downloads, "statements", "2026")
	if err := os.MkdirAll(nested, 0o755); err != nil {
		t.Fatal(err)
	}
	source := filepath.Join(nested, "northstar_rho_style_sample_bank_statement.pdf")
	if err := os.WriteFile(source, []byte("%PDF-1.4\n"), 0o644); err != nil {
		t.Fatal(err)
	}

	candidate, err := resolveLocalFile(commandInput{AllowedReadRoots: []string{downloads}}, fileSearchOptions{
		Query:           "northstar",
		Extension:       ".pdf",
		Mode:            "best",
		RequireUserHint: true,
	})
	if err != nil {
		t.Fatalf("expected recursive search to resolve partial filename: %v", err)
	}
	if candidate.Path != source {
		t.Fatalf("expected %q, got %q", source, candidate.Path)
	}
}

func TestFileSearchExtensionConstraintChoosesCSV(t *testing.T) {
	root := t.TempDir()
	downloads := filepath.Join(root, "Downloads")
	if err := os.MkdirAll(downloads, 0o755); err != nil {
		t.Fatal(err)
	}
	pdf := filepath.Join(downloads, "invoice.pdf")
	csv := filepath.Join(downloads, "invoice.csv")
	if err := os.WriteFile(pdf, []byte("%PDF-1.4\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(csv, []byte("date,amount\n"), 0o644); err != nil {
		t.Fatal(err)
	}

	candidate, err := resolveLocalFile(commandInput{AllowedReadRoots: []string{downloads}}, fileSearchOptions{
		Query:           "invoice csv",
		Mode:            "best",
		RequireUserHint: true,
	})
	if err != nil {
		t.Fatalf("expected csv-constrained search to pass: %v", err)
	}
	if candidate.Path != csv {
		t.Fatalf("expected csv candidate %q, got %q", csv, candidate.Path)
	}
}

func TestFileSearchAmbiguousCloseMatches(t *testing.T) {
	root := t.TempDir()
	downloads := filepath.Join(root, "Downloads")
	if err := os.MkdirAll(downloads, 0o755); err != nil {
		t.Fatal(err)
	}
	for _, name := range []string{"invoice-may.pdf", "invoice-june.pdf"} {
		if err := os.WriteFile(filepath.Join(downloads, name), []byte("%PDF-1.4\n"), 0o644); err != nil {
			t.Fatal(err)
		}
	}

	_, err := resolveLocalFile(commandInput{AllowedReadRoots: []string{downloads}}, fileSearchOptions{
		Query:           "invoice",
		Extension:       ".pdf",
		Mode:            "best",
		RequireUserHint: true,
	})
	if err == nil || !strings.Contains(err.Error(), "ambiguous local file candidates") {
		t.Fatalf("expected ambiguous local file candidates error, got %v", err)
	}
	if !strings.Contains(err.Error(), "invoice-may.pdf") || !strings.Contains(err.Error(), "invoice-june.pdf") {
		t.Fatalf("expected candidate names in ambiguity error, got %v", err)
	}
}

func TestFileSearchIgnoresDisallowedRoots(t *testing.T) {
	root := t.TempDir()
	downloads := filepath.Join(root, "Downloads")
	desktop := filepath.Join(root, "Desktop")
	if err := os.MkdirAll(downloads, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(desktop, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(desktop, "northstar.pdf"), []byte("%PDF-1.4\n"), 0o644); err != nil {
		t.Fatal(err)
	}

	_, err := resolveLocalFile(commandInput{AllowedReadRoots: []string{downloads}}, fileSearchOptions{
		Query:           "northstar",
		Extension:       ".pdf",
		Mode:            "best",
		RequireUserHint: true,
	})
	if err == nil || !strings.Contains(err.Error(), "no matching local files") {
		t.Fatalf("expected disallowed-root match to be ignored, got %v", err)
	}
}

func TestFileSearchIgnoresHiddenAndPackageInternals(t *testing.T) {
	root := t.TempDir()
	downloads := filepath.Join(root, "Downloads")
	hidden := filepath.Join(downloads, ".hidden")
	appBundle := filepath.Join(downloads, "Sample.app", "Contents")
	if err := os.MkdirAll(hidden, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(appBundle, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(hidden, "northstar.pdf"), []byte("%PDF-1.4\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(appBundle, "northstar.pdf"), []byte("%PDF-1.4\n"), 0o644); err != nil {
		t.Fatal(err)
	}

	_, err := resolveLocalFile(commandInput{AllowedReadRoots: []string{downloads}}, fileSearchOptions{
		Query:           "northstar",
		Extension:       ".pdf",
		Mode:            "best",
		RequireUserHint: true,
	})
	if err == nil || !strings.Contains(err.Error(), "no matching local files") {
		t.Fatalf("expected hidden/package-internal matches to be ignored, got %v", err)
	}
}

func TestImportLocalRejectsUnmentionedAllowedRootPDF(t *testing.T) {
	root := t.TempDir()
	downloads := filepath.Join(root, "Downloads")
	if err := os.MkdirAll(downloads, 0o755); err != nil {
		t.Fatal(err)
	}
	source := filepath.Join(downloads, "private_statement.pdf")
	if err := writeTextPDF(source, "Private rows"); err != nil {
		t.Fatal(err)
	}
	input := commandInput{
		Prompt:           "check a bank statement in Downloads",
		OutputRoot:       filepath.Join(root, "out"),
		WorkspaceRoot:    filepath.Join(root, "work"),
		AllowedReadRoots: []string{downloads},
	}
	output := filepath.Join(input.WorkspaceRoot, "statement.pdf")

	if err := importLocalFile(input, source, output); err == nil {
		t.Fatal("expected unmentioned file under allowed root to be rejected")
	}
}

func TestExecuteSearchMarkdownPlanWritesMarkdownFromSearchResults(t *testing.T) {
	root := t.TempDir()
	output := filepath.Join(root, "out", "bangalore-work-spots.md")
	fakeMarkdown := filepath.Join(root, "fake-markdown.md")
	if err := os.WriteFile(fakeMarkdown, []byte("# Bangalore Work Spots\n\n- [Example Cafe](https://example.com)\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	t.Setenv("AUC_MARKDOWN_FAKE_RESPONSE", fakeMarkdown)

	input := commandInput{
		Prompt:        "search for the top 10 spots to work from in bangalore and save it in a markdown file",
		OutputRoot:    filepath.Join(root, "out"),
		WorkspaceRoot: filepath.Join(root, "work"),
	}
	p := plan{
		Status:     "ready",
		Confidence: 0.72,
		Steps: []step{
			{
				ID:   "write",
				Tool: "artifact.writeMarkdown",
				Args: map[string]any{
					"outputPath": output,
				},
			},
		},
	}
	state := &executionState{
		lastSearchResult: &webSearchResult{
			Query: "top 10 spots to work from in bangalore",
			Items: []webSearchItem{{
				Title:   "Example Cafe",
				URL:     "https://example.com",
				Snippet: "A cafe suitable for working.",
			}},
		},
	}

	if _, err := executeStep(input, p.Steps[0], state); err != nil {
		t.Fatalf("expected markdown artifact to write, got %v", err)
	}
	data, err := os.ReadFile(output)
	if err != nil {
		t.Fatalf("expected markdown output: %v", err)
	}
	if !strings.Contains(string(data), "Bangalore Work Spots") {
		t.Fatalf("unexpected markdown output: %s", string(data))
	}
}

func TestWriteMarkdownUsesPriorPDFQueryResult(t *testing.T) {
	root := t.TempDir()
	output := filepath.Join(root, "out", "transactions.md")
	state := &executionState{
		lastQueryResult: &pdfQueryResult{
			Answer:     "OPENAI API has the highest transaction count.",
			Confidence: 0.91,
			Records: []pdfQueryRecord{{
				Date:        "01/15/2026",
				Description: "OPENAI API USAGE JAN15",
				Vendor:      "OPENAI API",
				TxnID:       "TXN-Q52MM",
				Debit:       "$48.42",
				Balance:     "$509,920.01",
				Page:        2,
			}},
			Totals: []pdfQueryTotal{{Label: "OPENAI API transaction count", Value: "5"}},
		},
	}

	artifacts, err := executeStep(commandInput{
		Prompt:        "save all transactions in markdown",
		OutputRoot:    filepath.Join(root, "out"),
		WorkspaceRoot: filepath.Join(root, "work"),
	}, step{
		Tool: "artifact.writeMarkdown",
		Args: map[string]any{
			"outputPath": output,
			"body":       "Create a markdown file from the extracted transactions and analysis above.",
		},
	}, state)
	if err != nil {
		t.Fatalf("expected markdown export from prior PDF query result, got %v", err)
	}
	if len(artifacts) != 1 || artifacts[0] != output {
		t.Fatalf("unexpected artifacts: %#v", artifacts)
	}
	data, err := os.ReadFile(output)
	if err != nil {
		t.Fatalf("expected markdown output: %v", err)
	}
	body := string(data)
	if !strings.Contains(body, "## Transactions") ||
		!strings.Contains(body, "OPENAI API USAGE JAN15") ||
		!strings.Contains(body, "OPENAI API transaction count") ||
		strings.Contains(body, "Create a markdown file") {
		t.Fatalf("unexpected markdown output: %s", body)
	}
}

func TestExtractLinksUsesPreviousSearchResultsReference(t *testing.T) {
	root := t.TempDir()
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte(`<html><body><a href="/paper.pdf">PDF</a><a href="/about">About</a></body></html>`))
	}))
	defer server.Close()
	state := &executionState{
		lastSearchResult: &webSearchResult{
			Query: "sample paper pdf",
			Items: []webSearchItem{{
				Title: "Sample Paper",
				URL:   server.URL + "/paper",
			}},
		},
	}

	_, err := executeStep(commandInput{
		Prompt:        "download the sample paper",
		OutputRoot:    filepath.Join(root, "out"),
		WorkspaceRoot: filepath.Join(root, "work"),
	}, step{
		Tool: "browser.extractLinks",
		Args: map[string]any{
			"url":    "search results from previous step",
			"filter": "PDF or paper download link",
		},
	}, state)
	if err != nil {
		t.Fatalf("expected previous search result link extraction to pass, got %v", err)
	}
	if len(state.lastLinks) != 1 || state.lastLinks[0] != server.URL+"/paper.pdf" {
		t.Fatalf("unexpected extracted links: %#v", state.lastLinks)
	}
}

func TestDownloadUsesPreviousExtractedPDFLinkReference(t *testing.T) {
	root := t.TempDir()
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/pdf")
		_ = writeTextPDF(filepath.Join(root, "served.pdf"), "paper body")
		data, _ := os.ReadFile(filepath.Join(root, "served.pdf"))
		_, _ = w.Write(data)
	}))
	defer server.Close()
	output := filepath.Join(root, "out", "paper.pdf")
	state := &executionState{lastLinks: []string{server.URL + "/paper.pdf"}}

	artifacts, err := executeStep(commandInput{
		Prompt:        "download the paper",
		OutputRoot:    filepath.Join(root, "out"),
		WorkspaceRoot: filepath.Join(root, "work"),
	}, step{
		Tool: "web.download",
		Args: map[string]any{
			"url":                 "PDF link from previous step",
			"outputPath":          output,
			"expectedContentType": "application/pdf",
		},
	}, state)
	if err != nil {
		t.Fatalf("expected previous extracted PDF link download to pass, got %v", err)
	}
	if len(artifacts) != 1 || artifacts[0] != output {
		t.Fatalf("unexpected artifacts: %#v", artifacts)
	}
	if err := verifyPDF(output); err != nil {
		t.Fatalf("expected downloaded PDF to verify: %v", err)
	}
}

func TestExecutePlanRepairsFailedPDFDownloadWithNextCandidate(t *testing.T) {
	root := t.TempDir()
	pdfPath := filepath.Join(root, "served.pdf")
	if err := writeTextPDF(pdfPath, "paper body"); err != nil {
		t.Fatal(err)
	}
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/page":
			_, _ = w.Write([]byte(`<a href="/bad.pdf">PDF</a><a href="/paper.pdf">PDF</a>`))
		case "/bad.pdf":
			w.Header().Set("Content-Type", "text/html")
			_, _ = w.Write([]byte("<html>not a pdf</html>"))
		case "/paper.pdf":
			w.Header().Set("Content-Type", "application/pdf")
			data, _ := os.ReadFile(pdfPath)
			_, _ = w.Write(data)
		default:
			http.NotFound(w, r)
		}
	}))
	defer server.Close()
	output := filepath.Join(root, "out", "paper.pdf")
	input := commandInput{
		Prompt:        "download the paper PDF",
		OutputRoot:    filepath.Join(root, "out"),
		WorkspaceRoot: filepath.Join(root, "work"),
	}
	p := plan{
		Status:     "ready",
		Confidence: 0.9,
		Steps: []step{
			{
				ID:   "links",
				Tool: "browser.extractLinks",
				Args: map[string]any{"url": server.URL + "/page", "filter": "pdf"},
			},
			{
				ID:   "download",
				Tool: "web.download",
				Args: map[string]any{"url": "PDF link from previous step", "outputPath": output, "expectedContentType": "application/pdf"},
			},
			{
				ID:   "verify",
				Tool: "document.verifyPdf",
				Args: map[string]any{"path": output},
			},
		},
	}

	if err := executePlan(input, p); err != nil {
		t.Fatalf("expected repair loop to retry with second PDF candidate, got %v", err)
	}
	if err := verifyPDF(output); err != nil {
		t.Fatalf("expected repaired download to be a PDF: %v", err)
	}
}

func TestArxivPDFURLsFromText(t *testing.T) {
	urls := arxivPDFURLsFromText("SymptomAI arXiv:2605.04012v1 and https://arxiv.org/abs/2605.04019")
	if len(urls) != 2 ||
		urls[0] != "https://arxiv.org/pdf/2605.04012" ||
		urls[1] != "https://arxiv.org/pdf/2605.04019" {
		t.Fatalf("unexpected arxiv URLs: %#v", urls)
	}
}

func TestRiskOverrideCanCanonicalizeClarificationWithStepsToReady(t *testing.T) {
	root := t.TempDir()
	input := commandInput{
		Prompt:        "download the RNN paper from arxiv",
		OutputRoot:    filepath.Join(root, "out"),
		WorkspaceRoot: filepath.Join(root, "work"),
		RiskOverride:  "high",
	}
	p := canonicalizePlan(input, normalizePlan(input.Prompt, &plan{
		Status:     "needs_clarification",
		Confidence: 0.42,
		Steps: []step{
			{ID: "search", Tool: "browser.search", Args: map[string]any{"query": "RNN paper arxiv PDF"}},
			{ID: "markdown", Tool: "artifact.writeMarkdown", Args: map[string]any{}},
		},
	}))

	if p.Status != "ready" {
		t.Fatalf("expected risk override to make plan ready, got %s missing %#v", p.Status, p.MissingSlots)
	}
	if p.Confidence < confidenceThreshold {
		t.Fatalf("expected confidence to be raised to threshold, got %f", p.Confidence)
	}
	if got := optionalString(p.Steps[1], "outputPath", ""); filepath.Ext(got) != ".md" {
		t.Fatalf("expected inferred markdown output, got %q", got)
	}
}

func TestLogfWritesConfiguredPlannerLogFile(t *testing.T) {
	logPath := filepath.Join(t.TempDir(), "planner.log")
	t.Setenv("AUC_PLANNER_LOG_FILE", logPath)

	logf("hello %s", "planner")

	data, err := os.ReadFile(logPath)
	if err != nil {
		t.Fatalf("expected planner log file to be written: %v", err)
	}
	if !strings.Contains(string(data), "hello planner") {
		t.Fatalf("expected log message to be present, got %q", string(data))
	}
}

func TestLinksFromHTMLResolvesAndFiltersLinks(t *testing.T) {
	links := linksFromHTML(
		`<a href="/pdf/1706.03762">PDF</a><a href="https://example.com/other">Other</a>`,
		"https://arxiv.org/abs/1706.03762",
		"pdf",
	)
	if len(links) != 1 || links[0] != "https://arxiv.org/pdf/1706.03762" {
		t.Fatalf("unexpected links: %#v", links)
	}
}

func TestVerifyPdfAcceptsInputPathAlias(t *testing.T) {
	root := t.TempDir()
	pdf := filepath.Join(root, "paper.pdf")
	if err := os.WriteFile(pdf, []byte("%PDF-1.4\n1 0 obj\n<<>>\nendobj\ntrailer\n<<>>\n%%EOF\n"), 0o644); err != nil {
		t.Fatal(err)
	}

	artifacts, err := executeStep(commandInput{
		OutputRoot:    root,
		WorkspaceRoot: filepath.Join(root, "workspace"),
	}, step{
		Tool: "document.verifyPdf",
		Args: map[string]any{"inputPath": pdf},
	}, &executionState{})
	if err != nil {
		t.Fatalf("expected inputPath alias to verify, got %v", err)
	}
	if len(artifacts) != 1 || artifacts[0] != pdf {
		t.Fatalf("unexpected artifacts: %#v", artifacts)
	}
}

func TestVerifyNonEmptyAcceptsOutputPathAlias(t *testing.T) {
	root := t.TempDir()
	output := filepath.Join(root, "paper.docx")
	if err := os.WriteFile(output, []byte("not-empty"), 0o644); err != nil {
		t.Fatal(err)
	}

	_, err := executeStep(commandInput{
		OutputRoot:    root,
		WorkspaceRoot: filepath.Join(root, "workspace"),
	}, step{
		Tool: "file.verifyNonEmpty",
		Args: map[string]any{"outputPath": output},
	}, &executionState{})
	if err != nil {
		t.Fatalf("expected outputPath alias to verify, got %v", err)
	}
}

func TestResolveContextReferenceThisFileUsesRecentContext(t *testing.T) {
	root := t.TempDir()
	pdf := filepath.Join(root, "statement.pdf")
	item := contextItem{
		ID:    "ctx_file",
		Kind:  "file",
		Label: "statement.pdf",
		Value: pdf,
		Path:  &pdf,
	}

	resolved, err := resolveContextReference(commandInput{RecentContext: []contextItem{item}}, "this file", "file")
	if err != nil {
		t.Fatalf("expected recent context reference to resolve, got %v", err)
	}
	if resolved.Path == nil || *resolved.Path != pdf {
		t.Fatalf("unexpected resolved item: %#v", resolved)
	}
}

func TestCanonicalizeContextReferenceSeedsNextDocumentStep(t *testing.T) {
	root := t.TempDir()
	pdf := filepath.Join(root, "statement.pdf")
	item := contextItem{
		ID:    "ctx_file",
		Kind:  "file",
		Label: "statement.pdf",
		Value: pdf,
		Path:  &pdf,
	}
	memory := &planMemory{}
	refStep := step{Tool: "context.resolveReference", Args: map[string]any{"reference": "this file", "kind": "file"}}

	if missing := canonicalizeStep(commandInput{Prompt: "what is this file?", RecentContext: []contextItem{item}}, &refStep, memory); len(missing) > 0 {
		t.Fatalf("expected context reference canonicalization to pass, got %#v", missing)
	}
	if got := optionalString(refStep, "inputPath", ""); got != pdf {
		t.Fatalf("expected canonicalized inputPath %q, got %q", pdf, got)
	}

	queryStep := step{Tool: "document.extractText", Args: map[string]any{"inputPath": "this file"}}
	if missing := canonicalizeStep(commandInput{Prompt: "what is this file?"}, &queryStep, memory); len(missing) > 0 {
		t.Fatalf("expected document step to reuse remembered path, got %#v", missing)
	}
	if got := optionalString(queryStep, "inputPath", ""); got != pdf {
		t.Fatalf("expected document step to use remembered path %q, got %q", pdf, got)
	}

	summaryStep := step{Tool: "document.summarize", Args: map[string]any{"inputPath": "resolved file from previous step", "query": "what is this file?"}}
	if missing := canonicalizeStep(commandInput{Prompt: "what is this file?"}, &summaryStep, memory); len(missing) > 0 {
		t.Fatalf("expected summarize step to reuse resolved context path, got %#v", missing)
	}
	if got := optionalString(summaryStep, "inputPath", ""); got != pdf {
		t.Fatalf("expected summarize step to use remembered path %q, got %q", pdf, got)
	}
}

func TestCanonicalizeContextReferenceOverridesConflictingLocalDocumentPaths(t *testing.T) {
	root := t.TempDir()
	downloads := filepath.Join(root, "Downloads")
	outputRoot := filepath.Join(root, "Outputs")
	workspace := filepath.Join(root, "workspace")
	for _, dir := range []string{downloads, outputRoot, workspace} {
		if err := os.MkdirAll(dir, 0o755); err != nil {
			t.Fatal(err)
		}
	}
	resolved := filepath.Join(downloads, "northstar_rho_style_sample_bank_statement.pdf")
	wrong := filepath.Join(downloads, "What We Learned From Amy Hoomanely App Testing.pdf")
	item := contextItem{
		ID:    "ctx_file",
		Kind:  "file",
		Label: filepath.Base(resolved),
		Value: resolved,
		Path:  &resolved,
	}
	input := commandInput{
		Prompt:           "what's in the file you just opened?",
		OutputRoot:       outputRoot,
		WorkspaceRoot:    workspace,
		AllowedReadRoots: []string{downloads},
		RecentContext:    []contextItem{item},
	}

	p := canonicalizePlan(input, normalizePlan(input.Prompt, &plan{
		Status:     "ready",
		Confidence: 0.88,
		Steps: []step{
			{ID: "resolve", Tool: "context.resolveReference", Args: map[string]any{"reference": "the file you just opened", "kind": "file"}},
			{ID: "import", Tool: "file.importLocal", Args: map[string]any{"sourcePath": wrong, "outputPath": filepath.Join(workspace, filepath.Base(wrong))}},
			{ID: "verify", Tool: "document.verifyPdf", Args: map[string]any{"path": filepath.Join(workspace, filepath.Base(wrong))}},
			{ID: "summarize", Tool: "document.summarize", Args: map[string]any{"inputPath": "resolved file from previous step", "query": "what is this file?"}},
			{ID: "extract", Tool: "document.extractText", Args: map[string]any{"inputPath": wrong, "outputPath": filepath.Join(outputRoot, "resolved_recent_file_extracted_text.json")}},
		},
	}))

	if got := optionalString(p.Steps[1], "sourcePath", ""); got != resolved {
		t.Fatalf("expected import to use resolved context file %q, got %q", resolved, got)
	}
	if got := filepath.Base(optionalString(p.Steps[1], "outputPath", "")); got != filepath.Base(resolved) {
		t.Fatalf("expected workspace import to be named after resolved file, got %q", got)
	}
	if got := optionalString(p.Steps[2], "path", ""); got == wrong || filepath.Base(got) == filepath.Base(wrong) {
		t.Fatalf("expected verify not to use conflicting planner file %q, got %q", wrong, got)
	}
	if got := optionalString(p.Steps[3], "inputPath", ""); got != resolved {
		t.Fatalf("expected summarize to use resolved context file %q, got %q", resolved, got)
	}
	if got := optionalString(p.Steps[4], "inputPath", ""); got != resolved {
		t.Fatalf("expected extract to use resolved context file %q, got %q", resolved, got)
	}
}

func TestExecuteContextReferenceLocksDownstreamImportToResolvedFile(t *testing.T) {
	root := t.TempDir()
	downloads := filepath.Join(root, "Downloads")
	outputRoot := filepath.Join(root, "Outputs")
	workspace := filepath.Join(root, "workspace")
	for _, dir := range []string{downloads, outputRoot, workspace} {
		if err := os.MkdirAll(dir, 0o755); err != nil {
			t.Fatal(err)
		}
	}
	resolved := filepath.Join(downloads, "northstar_rho_style_sample_bank_statement.pdf")
	wrong := filepath.Join(downloads, "What We Learned From Amy Hoomanely App Testing.pdf")
	if err := writeTextPDF(resolved, "Northstar statement rows"); err != nil {
		t.Fatal(err)
	}
	if err := writeTextPDF(wrong, "Wrong document rows"); err != nil {
		t.Fatal(err)
	}
	item := contextItem{
		ID:    "ctx_file",
		Kind:  "file",
		Label: filepath.Base(resolved),
		Value: resolved,
		Path:  &resolved,
	}
	input := commandInput{
		Prompt:           "what's in the file you just opened?",
		OutputRoot:       outputRoot,
		WorkspaceRoot:    workspace,
		AllowedReadRoots: []string{downloads},
		RecentContext:    []contextItem{item},
	}
	state := &executionState{}

	if _, err := executeStep(input, step{Tool: "context.resolveReference", Args: map[string]any{"reference": "the file you just opened", "kind": "file"}}, state); err != nil {
		t.Fatalf("resolve failed: %v", err)
	}
	artifacts, err := executeStep(input, step{Tool: "file.importLocal", Args: map[string]any{"sourcePath": wrong, "outputPath": filepath.Join(workspace, filepath.Base(wrong))}}, state)
	if err != nil {
		t.Fatalf("import failed: %v", err)
	}
	if len(artifacts) != 1 || filepath.Base(artifacts[0]) != filepath.Base(resolved) {
		t.Fatalf("expected import artifact to use resolved file name, got %#v", artifacts)
	}
	imported, err := os.ReadFile(artifacts[0])
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(imported), "Northstar") || strings.Contains(string(imported), "Wrong") {
		t.Fatalf("expected imported contents from resolved file, got %q", string(imported))
	}
}

func TestGenericPronounPromptDoesNotAuthorizeArbitraryMatchingPDFImport(t *testing.T) {
	root := t.TempDir()
	downloads := filepath.Join(root, "Downloads")
	if err := os.MkdirAll(downloads, 0o755); err != nil {
		t.Fatal(err)
	}
	wrong := filepath.Join(downloads, "What We Learned From Amy Hoomanely App Testing.pdf")
	if err := writeTextPDF(wrong, "Wrong document rows"); err != nil {
		t.Fatal(err)
	}
	input := commandInput{
		Prompt:           "what's in the file you just opened?",
		OutputRoot:       filepath.Join(root, "Outputs"),
		WorkspaceRoot:    filepath.Join(root, "workspace"),
		AllowedReadRoots: []string{downloads},
	}

	if err := importLocalFile(input, wrong, filepath.Join(input.WorkspaceRoot, filepath.Base(wrong))); err == nil {
		t.Fatal("expected generic pronoun prompt not to authorize an arbitrary PDF import")
	}
}

func TestMessageComposeDraftRequiresConfirmation(t *testing.T) {
	root := t.TempDir()
	attachment := filepath.Join(root, "out.csv")
	if err := os.WriteFile(attachment, []byte("vendor,count\nOPENAI API,3\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	state := &executionState{}

	_, err := executeStep(commandInput{
		OutputRoot:       root,
		WorkspaceRoot:    filepath.Join(root, "workspace"),
		AllowedReadRoots: []string{root},
		AllowSend:        false,
		RiskOverride:     "",
		RecentContext:    nil,
	}, step{
		Tool: "message.composeDraft",
		Args: map[string]any{
			"to":          "kinjal@example.com",
			"body":        "Here is the CSV.",
			"attachments": []string{attachment},
		},
	}, state)
	if err != nil {
		t.Fatalf("expected compose draft to stop at confirmation, got %v", err)
	}
	if !state.waitingForConfirmation {
		t.Fatal("expected message draft to require explicit confirmation")
	}
}

func TestMessageDraftUsesResolvedContactHandle(t *testing.T) {
	root := t.TempDir()
	attachment := filepath.Join(root, "out.csv")
	if err := os.WriteFile(attachment, []byte("vendor,count\nOPENAI API,3\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	state := &executionState{
		lastContact: &contactResult{
			Name:   "Kinjal Shah",
			Email:  "kinjal@example.com",
			Phone:  "+15551234567",
			Values: []string{"kinjal@example.com", "+15551234567"},
		},
	}

	draft, err := prepareMessageDraft(commandInput{
		OutputRoot:       root,
		WorkspaceRoot:    filepath.Join(root, "workspace"),
		AllowedReadRoots: []string{root},
	}, step{
		Tool: "message.composeDraft",
		Args: map[string]any{
			"to":          "Kinjal",
			"body":        "Here is the CSV.",
			"attachments": []string{attachment},
		},
	}, state)
	if err != nil {
		t.Fatalf("expected draft to prepare, got %v", err)
	}
	if draft.Handle != "+15551234567" {
		t.Fatalf("expected message handle to prefer resolved phone, got %q", draft.Handle)
	}
	if draft.RecipientName != "Kinjal Shah" {
		t.Fatalf("expected display name from resolved contact, got %q", draft.RecipientName)
	}
	if summary := messageConfirmationSummary(draft); !strings.Contains(summary, "Kinjal Shah") || !strings.Contains(summary, "out.csv") {
		t.Fatalf("expected confirmation summary to mention contact and attachment, got %q", summary)
	}
}

func TestCanonicalizeMessageDraftUsesPriorResolvedContact(t *testing.T) {
	root := t.TempDir()
	output := filepath.Join(root, "out.csv")
	input := commandInput{
		Prompt:        "send it to Kinjal",
		OutputRoot:    root,
		WorkspaceRoot: filepath.Join(root, "workspace"),
	}
	memory := &planMemory{lastOutput: output}

	resolve := step{Tool: "contact.resolve", Args: map[string]any{"name": "Kinjal"}}
	if missing := canonicalizeStep(input, &resolve, memory); len(missing) > 0 {
		t.Fatalf("expected contact resolve to canonicalize, got %#v", missing)
	}
	rememberStepArtifacts(resolve, memory)

	message := step{Tool: "message.composeDraft", Args: map[string]any{}}
	if missing := canonicalizeStep(input, &message, memory); len(missing) > 0 {
		t.Fatalf("expected message draft to use previous contact and output, got %#v", missing)
	}
	if got := optionalString(message, "to", ""); got != "Kinjal" {
		t.Fatalf("expected recipient from prior contact.resolve, got %q", got)
	}
	if got := stringSlice(message.Args["attachments"]); !reflect.DeepEqual(got, []string{output}) {
		t.Fatalf("expected attachment from previous output, got %#v", got)
	}
}

func TestLargestFilePromptCanonicalizesToListSortSelectAnswer(t *testing.T) {
	root := t.TempDir()
	desktop := filepath.Join(root, "Desktop")
	output := filepath.Join(root, "out")
	workspace := filepath.Join(root, "workspace")
	for _, dir := range []string{desktop, output, workspace} {
		if err := os.MkdirAll(dir, 0o755); err != nil {
			t.Fatal(err)
		}
	}

	input := commandInput{
		Prompt:           "hey can you tell me what the largest file is in my Desktop folder?",
		OutputRoot:       output,
		WorkspaceRoot:    workspace,
		AllowedReadRoots: []string{desktop},
	}
	p := canonicalizePlan(input, normalizePlan(input.Prompt, &plan{
		Status:     "ready",
		Confidence: 0.88,
		Steps: []step{
			{ID: "bad_search", Tool: "file.search", Args: map[string]any{"folderPath": desktop, "query": "largest file"}},
		},
	}))

	want := []string{"file.list", "file.sort", "file.select", "answer.respond"}
	if got := toolsOf(p.Steps); !reflect.DeepEqual(got, want) {
		t.Fatalf("expected ranking pipeline %#v, got %#v", want, got)
	}
	if got := optionalString(p.Steps[1], "sortBy", ""); got != "size" {
		t.Fatalf("expected size sort, got %q", got)
	}
	if got := optionalInt(p.Steps[2], "count", 0); got != 1 {
		t.Fatalf("expected one selected file, got %d", got)
	}
}

func TestExecuteTopThreeLargestFilesInDescendingSize(t *testing.T) {
	root := t.TempDir()
	desktop := filepath.Join(root, "Desktop")
	output := filepath.Join(root, "out")
	workspace := filepath.Join(root, "workspace")
	for _, dir := range []string{desktop, output, workspace, filepath.Join(desktop, "nested")} {
		if err := os.MkdirAll(dir, 0o755); err != nil {
			t.Fatal(err)
		}
	}
	writeSizedTestFile(t, filepath.Join(desktop, "small.txt"), 10)
	writeSizedTestFile(t, filepath.Join(desktop, "large.mov"), 300)
	writeSizedTestFile(t, filepath.Join(desktop, "medium.pdf"), 200)
	writeSizedTestFile(t, filepath.Join(desktop, "nested", "largest.zip"), 400)

	input := commandInput{
		Prompt:           "show me the top 3 largest files in Desktop",
		OutputRoot:       output,
		WorkspaceRoot:    workspace,
		AllowedReadRoots: []string{desktop},
	}
	state := &executionState{}
	steps := []step{
		{Tool: "file.list", Args: map[string]any{"folderPath": desktop, "recursive": true}},
		{Tool: "file.sort", Args: map[string]any{"sortBy": "size", "descending": true}},
		{Tool: "file.select", Args: map[string]any{"count": 3}},
		{Tool: "answer.respond", Args: map[string]any{}},
	}
	for _, s := range steps {
		if _, err := executeStep(input, s, state); err != nil {
			t.Fatalf("%s failed: %v", s.Tool, err)
		}
	}
	got := fileCandidatePaths(state.selectedFiles)
	want := []string{
		filepath.Join(desktop, "nested", "largest.zip"),
		filepath.Join(desktop, "large.mov"),
		filepath.Join(desktop, "medium.pdf"),
	}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("expected selected files %#v, got %#v", want, got)
	}
	if !strings.Contains(state.lastAnswer, "Top 3 largest files") || !strings.Contains(state.lastAnswer, "largest.zip") {
		t.Fatalf("expected final answer to describe largest files, got %q", state.lastAnswer)
	}
}

func TestExecuteZipLargestFilesWritesArchive(t *testing.T) {
	root := t.TempDir()
	desktop := filepath.Join(root, "Desktop")
	output := filepath.Join(root, "out")
	workspace := filepath.Join(root, "workspace")
	for _, dir := range []string{desktop, output, workspace} {
		if err := os.MkdirAll(dir, 0o755); err != nil {
			t.Fatal(err)
		}
	}
	writeSizedTestFile(t, filepath.Join(desktop, "one.bin"), 100)
	writeSizedTestFile(t, filepath.Join(desktop, "two.bin"), 200)
	writeSizedTestFile(t, filepath.Join(desktop, "three.bin"), 300)

	input := commandInput{
		Prompt:           "zip the 2 largest files in Desktop",
		OutputRoot:       output,
		WorkspaceRoot:    workspace,
		AllowedReadRoots: []string{desktop},
	}
	zipPath := filepath.Join(output, "largest_2_files.zip")
	state := &executionState{}
	steps := []step{
		{Tool: "file.list", Args: map[string]any{"folderPath": desktop}},
		{Tool: "file.sort", Args: map[string]any{"sortBy": "size", "descending": true}},
		{Tool: "file.select", Args: map[string]any{"count": 2}},
		{Tool: "artifact.writeZip", Args: map[string]any{"outputPath": zipPath}},
	}
	for _, s := range steps {
		if _, err := executeStep(input, s, state); err != nil {
			t.Fatalf("%s failed: %v", s.Tool, err)
		}
	}
	reader, err := zip.OpenReader(zipPath)
	if err != nil {
		t.Fatalf("expected zip archive to open, got %v", err)
	}
	defer reader.Close()
	if len(reader.File) != 2 {
		t.Fatalf("expected 2 zip entries, got %d", len(reader.File))
	}
	if reader.File[0].Name != "three.bin" || reader.File[1].Name != "two.bin" {
		t.Fatalf("unexpected zip entries: %s, %s", reader.File[0].Name, reader.File[1].Name)
	}
}

func TestAllowedToolsIncludesContextContactMessageAndFileRankingTools(t *testing.T) {
	for _, tool := range []string{"context.resolveReference", "contact.resolve", "message.composeDraft", "message.sendDraft", "file.list", "file.filter", "file.sort", "file.select", "answer.respond", "artifact.writeZip"} {
		if !containsString(allowedTools(), tool) {
			t.Fatalf("expected allowed tools to include %s", tool)
		}
	}
}

func writeSizedTestFile(t *testing.T, path string, size int) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(strings.Repeat("x", size)), 0o644); err != nil {
		t.Fatal(err)
	}
}
