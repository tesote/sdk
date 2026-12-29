package v2_test

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strconv"
	"strings"
	"testing"
	"time"

	tesote "github.com/tesote/sdk/go"
	"github.com/tesote/sdk/go/v2"
)

// newClient builds a test transport pinned to the given httptest.Server.
func newClient(t *testing.T, srv *httptest.Server, tune ...func(*tesote.Options)) *tesote.Client {
	t.Helper()
	opts := tesote.Options{
		APIKey:     "secret-key",
		BaseURL:    srv.URL,
		Sleep:      func(_ context.Context, _ time.Duration) error { return nil },
		RandUint63: func() uint64 { return 0 },
	}
	for _, f := range tune {
		f(&opts)
	}
	c, err := tesote.NewClient(opts)
	if err != nil {
		t.Fatalf("NewClient: %v", err)
	}
	return c
}

// sent is one request a scripted server got.
type sent struct {
	method, path string
	header       http.Header
	query        url.Values
	body         map[string]any
}

// scripted answers requests in order, each with 200 unless the body starts with a status, as in
// "503 {}". It returns a v2 client and the requests it got.
func scripted(t *testing.T, answers ...string) (*v2.V2Client, *[]sent) {
	t.Helper()
	srv, got := scriptedServer(t, answers...)
	return v2.New(newClient(t, srv)), got
}

// scriptedServer is the server of scripted.
func scriptedServer(t *testing.T, answers ...string) (*httptest.Server, *[]sent) {
	t.Helper()
	var got []sent
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		s := sent{method: r.Method, path: r.URL.EscapedPath(), header: r.Header, query: r.URL.Query()}
		if raw, _ := io.ReadAll(r.Body); len(raw) > 0 {
			if err := json.Unmarshal(raw, &s.body); err != nil {
				t.Errorf("body %q: %v", raw, err)
			}
		}
		got = append(got, s)
		if len(got) > len(answers) {
			t.Errorf("request %d was not expected: %+v", len(got), s)
			return
		}
		body := answers[len(got)-1]
		if status, rest, ok := strings.Cut(body, " "); ok {
			if code, err := strconv.Atoi(status); err == nil {
				w.WriteHeader(code)
				body = rest
			}
		}
		_, _ = io.WriteString(w, body)
	}))
	t.Cleanup(srv.Close)
	return srv, &got
}
