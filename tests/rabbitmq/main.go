// Command rabbitmq posts and reads Testkube run results on a RabbitMQ queue,
// over TLS, with Go's FIPS 140-3 mode on.
//
// Two modes, one per Testkube template:
//
//	go run . publish   post one message for this run        (rabbitmq-notify template)
//	go run . read      read every waiting message and check (rabbitmq-read template)
//	                   that the producer is still making progress
//
// The templates build it with GOFIPS140=v1.0.0. That compiles in the frozen
// Go Cryptographic Module v1.0.0 (CMVP certificate #5247) and turns FIPS 140-3
// mode on, so TLS to the broker only uses approved algorithms. The program stops
// when FIPS mode is off, unless FIPS_REQUIRED=false.
//
// Environment, both modes:
//
//	RABBITMQ_HOST      broker address (default rabbitmq.rabbitmq.svc.cluster.local)
//	RABBITMQ_PORT      AMQPS port (default 5671)
//	RABBITMQ_USERNAME  from the rabbitmq-credentials Secret
//	RABBITMQ_PASSWORD  from the rabbitmq-credentials Secret, never printed
//	RABBITMQ_CA        lab CA certificate (PEM), from the rabbitmq-ca ConfigMap
//	QUEUE              queue name (default test-results)
//
// publish also reads RESULTS_FILE, RUN_STATUS, WORKFLOW, EXECUTION_NAME,
// EXECUTION_ID and EXECUTION_URL, which the template sets from Testkube.
// read also reads MAX_AGE_MINUTES (default 15) and OUT_DIR (default /data/artifacts).
package main

import (
	"context"
	"crypto/fips140"
	"crypto/tls"
	"crypto/x509"
	"encoding/json"
	"encoding/xml"
	"errors"
	"fmt"
	"net"
	"net/url"
	"os"
	"path/filepath"
	"runtime/debug"
	"strconv"
	"strings"
	"time"

	amqp "github.com/rabbitmq/amqp091-go"
)

func main() {
	if len(os.Args) != 2 || (os.Args[1] != "publish" && os.Args[1] != "read") {
		fmt.Fprintln(os.Stderr, "usage: rabbitmq publish|read")
		os.Exit(2)
	}
	if err := checkFIPS(); err != nil {
		fmt.Println(err)
		os.Exit(1)
	}
	var err error
	if os.Args[1] == "publish" {
		err = publish()
	} else {
		err = read()
	}
	if err != nil {
		fmt.Println(err)
		os.Exit(1)
	}
}

// checkFIPS prints whether FIPS 140-3 mode is on and which module was compiled in.
func checkFIPS() error {
	module := buildSetting("GOFIPS140")
	if module == "" {
		module = "not set"
	}
	if fips140.Enabled() {
		fmt.Printf("FIPS 140-3 mode: on (Go Cryptographic Module, GOFIPS140=%s)\n", module)
		return nil
	}
	fmt.Printf("FIPS 140-3 mode: off (GOFIPS140=%s)\n", module)
	if env("FIPS_REQUIRED", "true") == "false" {
		return nil
	}
	return errors.New("stopping: FIPS 140-3 mode is off. Build with GOFIPS140=v1.0.0, or set FIPS_REQUIRED=false")
}

// buildSetting reads a setting the Go toolchain recorded in the binary, such as GOFIPS140.
func buildSetting(key string) string {
	if info, ok := debug.ReadBuildInfo(); ok {
		for _, s := range info.Settings {
			if s.Key == key {
				return s.Value
			}
		}
	}
	return os.Getenv(key)
}

// connect opens an AMQPS connection and prints the TLS version and cipher it got.
func connect() (*amqp.Connection, error) {
	host := env("RABBITMQ_HOST", "rabbitmq.rabbitmq.svc.cluster.local")
	address := net.JoinHostPort(host, env("RABBITMQ_PORT", "5671"))
	user, password := os.Getenv("RABBITMQ_USERNAME"), os.Getenv("RABBITMQ_PASSWORD")
	if user == "" || password == "" {
		return nil, errors.New("RABBITMQ_USERNAME and RABBITMQ_PASSWORD must come from the rabbitmq-credentials Secret")
	}

	config := &tls.Config{ServerName: host, MinVersion: tls.VersionTLS12}
	if pem := os.Getenv("RABBITMQ_CA"); pem != "" {
		pool := x509.NewCertPool()
		if !pool.AppendCertsFromPEM([]byte(pem)) {
			return nil, errors.New("RABBITMQ_CA does not hold a PEM certificate")
		}
		config.RootCAs = pool
	}

	// No path in the URL means the default vhost "/".
	uri := url.URL{Scheme: "amqps", User: url.UserPassword(user, password), Host: address}
	conn, err := amqp.DialTLS(uri.String(), config)
	if err != nil {
		return nil, fmt.Errorf("could not reach RabbitMQ on %s over TLS: %s", address, hide(err.Error(), password))
	}
	state := conn.ConnectionState()
	fmt.Printf("Connected to %s over %s, cipher %s\n", address, tls.VersionName(state.Version), tls.CipherSuiteName(state.CipherSuite))
	return conn, nil
}

// hide removes the password from a message, in case a library echoes the URL.
func hide(text, password string) string {
	text = strings.ReplaceAll(text, password, "****")
	return strings.ReplaceAll(text, url.QueryEscape(password), "****")
}

// message is what goes on the queue, one per run. Same fields as the earlier Python step.
type message struct {
	Workflow     string   `json:"workflow"`
	Execution    string   `json:"execution"`
	ExecutionID  string   `json:"execution_id"`
	Status       string   `json:"status"`
	SentAt       string   `json:"sent_at"`
	Link         string   `json:"link"`
	ChecksPassed *int     `json:"checks_passed,omitempty"`
	ChecksFailed *int     `json:"checks_failed,omitempty"`
	FailedChecks []string `json:"failed_checks,omitempty"`
}

// checkResults is the part of the stack checker's results.json that the message uses.
type checkResults struct {
	Status string `json:"status"`
	Passed *int   `json:"passed"`
	Failed *int   `json:"failed"`
	Checks []struct {
		Name   string `json:"name"`
		Passed bool   `json:"passed"`
	} `json:"checks"`
}

// buildMessage fills the message from the Testkube variables and the optional results file.
func buildMessage(now time.Time) message {
	m := message{
		Workflow:    os.Getenv("WORKFLOW"),
		Execution:   os.Getenv("EXECUTION_NAME"),
		ExecutionID: os.Getenv("EXECUTION_ID"),
		Status:      os.Getenv("RUN_STATUS"),
		SentAt:      now.UTC().Format(time.RFC3339),
		Link:        os.Getenv("EXECUTION_URL"),
	}
	if path := os.Getenv("RESULTS_FILE"); path != "" {
		if data, err := os.ReadFile(path); err == nil {
			var r checkResults
			if json.Unmarshal(data, &r) == nil {
				if r.Status != "" {
					m.Status = r.Status
				}
				m.ChecksPassed, m.ChecksFailed = r.Passed, r.Failed
				for _, c := range r.Checks {
					if !c.Passed {
						m.FailedChecks = append(m.FailedChecks, c.Name)
					}
				}
			}
		}
	}
	if m.Status != "passed" && m.Status != "failed" {
		m.Status = "unknown"
	}
	return m
}

func publish() error {
	queue := env("QUEUE", "test-results")
	now := time.Now()
	body, err := json.Marshal(buildMessage(now))
	if err != nil {
		return err
	}

	conn, err := connect()
	if err != nil {
		return err
	}
	defer conn.Close()
	ch, err := conn.Channel()
	if err != nil {
		return err
	}
	q, err := ch.QueueDeclare(queue, true, false, false, false, nil)
	if err != nil {
		return err
	}
	if err := ch.Confirm(false); err != nil { // the broker acks each message it stores
		return err
	}

	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	confirm, err := ch.PublishWithDeferredConfirmWithContext(ctx, "", queue, false, false, amqp.Publishing{
		ContentType:  "application/json",
		DeliveryMode: amqp.Persistent,
		Timestamp:    now,
		Body:         body,
	})
	if err != nil {
		return err
	}
	if acked, err := confirm.WaitContext(ctx); err != nil || !acked {
		return fmt.Errorf("the broker did not confirm the message on queue '%s'", queue)
	}

	fmt.Printf("Posted to queue '%s', confirmed by the broker\n", queue)
	fmt.Printf("Messages already waiting in the queue: %d\n", q.Messages)
	pretty, _ := json.MarshalIndent(json.RawMessage(body), "", "  ")
	fmt.Println(string(pretty))
	return nil
}

// received is one message taken off the queue.
type received struct {
	message
	Raw   string    `json:"raw,omitempty"`
	Error string    `json:"error,omitempty"`
	Time  time.Time `json:"-"`
}

// check is one line of the read report, and one JUnit test case.
type check struct {
	Name   string `json:"name"`
	Passed bool   `json:"passed"`
	Detail string `json:"detail,omitempty"`
}

func read() error {
	queue := env("QUEUE", "test-results")
	maxAge := time.Duration(envInt("MAX_AGE_MINUTES", 15)) * time.Minute
	outDir := env("OUT_DIR", "/data/artifacts")

	conn, err := connect()
	if err != nil {
		return err
	}
	defer conn.Close()
	ch, err := conn.Channel()
	if err != nil {
		return err
	}
	if _, err := ch.QueueDeclare(queue, true, false, false, false, nil); err != nil {
		return err
	}

	var got []received
	var lastTag uint64
	for len(got) < 500 {
		d, ok, err := ch.Get(queue, false)
		if err != nil {
			return err
		}
		if !ok {
			break
		}
		got = append(got, parse(d.Body, d.Timestamp))
		lastTag = d.DeliveryTag
	}
	if lastTag != 0 {
		if err := ch.Ack(lastTag, true); err != nil { // one ack for everything read
			return err
		}
	}

	fmt.Printf("Read %d message(s) from queue '%s'\n", len(got), queue)
	for _, r := range got {
		fmt.Println("  " + describe(r))
	}

	now := time.Now()
	checks := evaluate(got, now, maxAge)
	failed := 0
	for _, c := range checks {
		mark := "PASS"
		if !c.Passed {
			mark, failed = "FAIL", failed+1
		}
		line := mark + " " + c.Name
		if c.Detail != "" {
			line += ": " + c.Detail
		}
		fmt.Println(line)
	}
	fmt.Printf("%d of %d checks passed\n", len(checks)-failed, len(checks))

	if err := writeReports(outDir, queue, now, got, checks); err != nil {
		return err
	}
	if failed > 0 {
		return fmt.Errorf("%d check(s) failed", failed)
	}
	return nil
}

// parse turns a message body into a received record, keeping bad bodies for the report.
func parse(body []byte, stamp time.Time) received {
	var r received
	if err := json.Unmarshal(body, &r.message); err != nil {
		r.Raw, r.Error = string(body), "not JSON"
		r.Time = stamp
		return r
	}
	if t, err := time.Parse(time.RFC3339, r.SentAt); err == nil {
		r.Time = t
	} else {
		r.Time = stamp // the AMQP timestamp, when the producer set one
	}
	return r
}

func describe(r received) string {
	if r.Error != "" {
		return "unreadable message (" + r.Error + ")"
	}
	counts := ""
	if r.ChecksPassed != nil && r.ChecksFailed != nil {
		counts = fmt.Sprintf("  %d of %d checks", *r.ChecksPassed, *r.ChecksPassed+*r.ChecksFailed)
	}
	return fmt.Sprintf("%s  %s%s  sent %s  %s", r.Execution, r.Status, counts, r.SentAt, r.Link)
}

// evaluate holds the progress rules. It is pure, so the tests can call it directly.
func evaluate(got []received, now time.Time, maxAge time.Duration) []check {
	checks := []check{{Name: "Queue has new messages", Passed: len(got) > 0}}
	if len(got) == 0 {
		checks[0].Detail = "nothing arrived since the last read, so the producer may have stopped"
	}

	var newest time.Time
	for _, r := range got {
		if r.Time.After(newest) {
			newest = r.Time
		}
	}
	recent := check{Name: "Newest message is recent"}
	switch {
	case newest.IsZero():
		recent.Detail = "no message with a time to check"
	case now.Sub(newest) > maxAge:
		recent.Detail = fmt.Sprintf("newest is %d minutes old, the limit is %d", int(now.Sub(newest).Minutes()), int(maxAge.Minutes()))
	default:
		recent.Passed = true
	}
	checks = append(checks, recent)

	var malformed, failedRuns []string
	for i, r := range got {
		if r.Error != "" || r.Workflow == "" || r.ExecutionID == "" || (r.Status != "passed" && r.Status != "failed") {
			malformed = append(malformed, "message "+strconv.Itoa(i+1))
		} else if r.Status == "failed" {
			failedRuns = append(failedRuns, r.Execution)
		}
	}
	checks = append(checks,
		check{Name: "Every message is well formed", Passed: len(malformed) == 0, Detail: list(malformed)},
		check{Name: "Every reported run passed", Passed: len(failedRuns) == 0, Detail: list(failedRuns)},
	)
	return checks
}

func list(items []string) string {
	if len(items) == 0 {
		return ""
	}
	return strings.Join(items, ", ")
}

type junitSuites struct {
	XMLName xml.Name     `xml:"testsuites"`
	Suites  []junitSuite `xml:"testsuite"`
}

type junitSuite struct {
	Name      string      `xml:"name,attr"`
	Tests     int         `xml:"tests,attr"`
	Failures  int         `xml:"failures,attr"`
	Timestamp string      `xml:"timestamp,attr"`
	Cases     []junitCase `xml:"testcase"`
}

type junitCase struct {
	Name      string        `xml:"name,attr"`
	Classname string        `xml:"classname,attr"`
	Failure   *junitFailure `xml:"failure,omitempty"`
}

type junitFailure struct {
	Message string `xml:"message,attr"`
	Text    string `xml:",chardata"`
}

// writeReports saves results.json and junit.xml, which Testkube shows as the test report.
func writeReports(dir, queue string, now time.Time, got []received, checks []check) error {
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	status := "passed"
	suite := junitSuite{Name: "rabbitmq-read", Tests: len(checks), Timestamp: now.UTC().Format(time.RFC3339)}
	for _, c := range checks {
		tc := junitCase{Name: c.Name, Classname: "rabbitmq." + queue}
		if !c.Passed {
			status = "failed"
			suite.Failures++
			tc.Failure = &junitFailure{Message: c.Detail, Text: c.Detail}
		}
		suite.Cases = append(suite.Cases, tc)
	}

	report := map[string]any{
		"queue":    queue,
		"read_at":  now.UTC().Format(time.RFC3339),
		"status":   status,
		"messages": got,
		"checks":   checks,
	}
	data, err := json.MarshalIndent(report, "", "  ")
	if err != nil {
		return err
	}
	if err := os.WriteFile(filepath.Join(dir, "results.json"), data, 0o644); err != nil {
		return err
	}
	xmlData, err := xml.MarshalIndent(junitSuites{Suites: []junitSuite{suite}}, "", "  ")
	if err != nil {
		return err
	}
	return os.WriteFile(filepath.Join(dir, "junit.xml"), append([]byte(xml.Header), xmlData...), 0o644)
}

func env(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}

func envInt(key string, fallback int) int {
	if v, err := strconv.Atoi(os.Getenv(key)); err == nil && v > 0 {
		return v
	}
	return fallback
}
