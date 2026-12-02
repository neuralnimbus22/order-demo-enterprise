package main

import (
	"encoding/xml"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestBuildMessageUsesTheResultsFile(t *testing.T) {
	dir := t.TempDir()
	results := filepath.Join(dir, "results.json")
	body := `{"status":"failed","passed":9,"failed":1,"checks":[{"name":"auth health","passed":true},{"name":"unknown sku is rejected","passed":false}]}`
	if err := os.WriteFile(results, []byte(body), 0o644); err != nil {
		t.Fatal(err)
	}
	t.Setenv("RESULTS_FILE", results)
	t.Setenv("RUN_STATUS", "passed")
	t.Setenv("WORKFLOW", "stack-checker")

	m := buildMessage(time.Date(2026, 12, 2, 17, 0, 0, 0, time.UTC))
	if m.Status != "failed" || *m.ChecksPassed != 9 || *m.ChecksFailed != 1 {
		t.Fatalf("status and counts should come from the results file, got %+v", m)
	}
	if len(m.FailedChecks) != 1 || m.FailedChecks[0] != "unknown sku is rejected" {
		t.Fatalf("failed checks = %v", m.FailedChecks)
	}
	if m.SentAt != "2026-12-02T17:00:00Z" {
		t.Fatalf("sent_at = %s", m.SentAt)
	}
}

func TestBuildMessageWithoutResultsFile(t *testing.T) {
	t.Setenv("RESULTS_FILE", "")
	t.Setenv("RUN_STATUS", "aborted")
	if m := buildMessage(time.Now()); m.Status != "unknown" || m.ChecksPassed != nil {
		t.Fatalf("expected status unknown and no counts, got %+v", m)
	}
}

func TestEvaluate(t *testing.T) {
	now := time.Date(2026, 12, 2, 17, 0, 0, 0, time.UTC)
	fresh := parse([]byte(`{"workflow":"stack-checker","execution":"stack-checker-7","execution_id":"a1","status":"passed","sent_at":"2026-12-02T16:55:00Z"}`), time.Time{})
	red := parse([]byte(`{"workflow":"stack-checker","execution":"stack-checker-8","execution_id":"a2","status":"failed","sent_at":"2026-12-02T16:56:00Z"}`), time.Time{})
	stale := parse([]byte(`{"workflow":"stack-checker","execution":"stack-checker-1","execution_id":"a0","status":"passed","sent_at":"2026-12-02T16:00:00Z"}`), time.Time{})
	junk := parse([]byte(`not json`), now)

	cases := []struct {
		name string
		got  []received
		want []bool // queue has new, newest is recent, well formed, every run passed
	}{
		{"healthy", []received{fresh}, []bool{true, true, true, true}},
		{"nothing arrived", nil, []bool{false, false, true, true}},
		{"producer stalled", []received{stale}, []bool{true, false, true, true}},
		{"a run failed", []received{fresh, red}, []bool{true, true, true, false}},
		{"bad body", []received{fresh, junk}, []bool{true, true, false, true}},
	}
	for _, tc := range cases {
		got := evaluate(tc.got, now, 15*time.Minute)
		for i, c := range got {
			if c.Passed != tc.want[i] {
				t.Errorf("%s: %q passed=%v, want %v (%s)", tc.name, c.Name, c.Passed, tc.want[i], c.Detail)
			}
		}
	}
}

func TestReportsAreWritten(t *testing.T) {
	dir := t.TempDir()
	checks := evaluate(nil, time.Now(), 15*time.Minute)
	if err := writeReports(dir, "stack-checker-results", time.Now(), nil, checks); err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile(filepath.Join(dir, "junit.xml"))
	if err != nil {
		t.Fatal(err)
	}
	var suites junitSuites
	if err := xml.Unmarshal(data, &suites); err != nil {
		t.Fatalf("junit.xml does not parse: %v", err)
	}
	if s := suites.Suites[0]; s.Tests != 4 || s.Failures != 2 {
		t.Fatalf("expected 4 tests and 2 failures, got %d and %d", s.Tests, s.Failures)
	}
}

func TestHideRemovesThePassword(t *testing.T) {
	out := hide("dial amqps://notifier:s3cret%2F@host:5671 failed, raw s3cret/", "s3cret/")
	if strings.Contains(out, "s3cret") {
		t.Fatalf("password still visible: %s", out)
	}
}
