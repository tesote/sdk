package tesote

import (
	"context"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

// answer is one scripted response of a scriptedServer.
type answer struct {
	status int
	body   string
}

// scriptedServer answers requests in order and counts them.
func scriptedServer(t *testing.T, answers ...answer) (*httptest.Server, *int32) {
	t.Helper()
	var hits int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		n := int(atomic.AddInt32(&hits, 1))
		if n > len(answers) {
			t.Errorf("request %d was not expected", n)
			return
		}
		w.WriteHeader(answers[n-1].status)
		_, _ = io.WriteString(w, answers[n-1].body)
	}))
	t.Cleanup(srv.Close)
	return srv, &hits
}

func TestDo_POSTIsSentOnceWhenTheServerFails(t *testing.T) {
	for _, status := range []int{502, 503, 504} {
		srv, hits := scriptedServer(t, answer{status, `{}`}, answer{200, `{}`}, answer{200, `{}`})
		c := newTestClient(t, srv)
		_, err := c.Do(context.Background(), "POST", "/v2/accounts/a1/sync", RequestOptions{IdempotencyKey: "mine"})
		if err == nil {
			t.Errorf("%d: expected an error", status)
		}
		if *hits != 1 {
			t.Errorf("%d: sent %d times, want 1", status, *hits)
		}
	}
}

func TestDo_OnlyAReadIsSentAgainUnasked(t *testing.T) {
	for method, want := range map[string]int32{"GET": 2, "HEAD": 2, "head": 2, "PROPPATCH": 1, "OPTIONS": 1} {
		srv, hits := scriptedServer(t, answer{503, ``}, answer{200, ``})
		_, err := newTestClient(t, srv).Do(context.Background(), method, "/v2/accounts", RequestOptions{})
		if *hits != want || (err != nil) != (want == 1) {
			t.Errorf("%s: sent %d times with err = %v, want %d", method, *hits, err, want)
		}
	}
}

func TestNewClient_RefusesARetryPolicyWithoutAnAttempt(t *testing.T) {
	var refused *ConfigError
	if _, err := NewClient(Options{APIKey: "k", RetryPolicy: RetryPolicy{MaxAttempts: -1}}); !errors.As(err, &refused) {
		t.Errorf("-1: err = %v, want a ConfigError", err)
	}
	if _, err := NewClient(Options{APIKey: "k", RetryPolicy: RetryPolicy{BaseDelay: time.Second}}); err != nil {
		t.Errorf("0, which means the default: err = %v", err)
	}
}

func TestDo_POSTIsSentOnceWhenTheConnectionDrops(t *testing.T) {
	var hits int32
	srv := httptest.NewServer(http.HandlerFunc(func(http.ResponseWriter, *http.Request) {
		atomic.AddInt32(&hits, 1)
		panic(http.ErrAbortHandler)
	}))
	defer srv.Close()
	c := newTestClient(t, srv)
	_, err := c.Do(context.Background(), "POST", "/v2/accounts/a1/sync", RequestOptions{})
	if !errors.Is(err, ErrNetwork) {
		t.Errorf("err = %v, want ErrNetwork", err)
	}
	if n := atomic.LoadInt32(&hits); n != 1 {
		t.Errorf("sent %d times, want 1", n)
	}
}

func TestDo_POSTIsSentAgainAfter429(t *testing.T) {
	srv, hits := scriptedServer(t, answer{429, `{"error_code":"RATE_LIMIT_EXCEEDED"}`}, answer{200, `{}`})
	c := newTestClient(t, srv)
	if _, err := c.Do(context.Background(), "POST", "/v2/accounts/a1/sync", RequestOptions{}); err != nil {
		t.Fatalf("Do: %v", err)
	}
	if *hits != 2 {
		t.Errorf("sent %d times, want 2", *hits)
	}
}

func TestDo_NeverRepeatsTheseCodes(t *testing.T) {
	for code, status := range map[string]int{"QUERY_TIMEOUT": 503, "SYNC_RATE_LIMIT_EXCEEDED": 429} {
		body := `{"error_code":"` + code + `","retry_after":3600}`
		srv, hits := scriptedServer(t, answer{status, body}, answer{200, `{}`})
		c := newTestClient(t, srv)
		_, err := c.Do(context.Background(), "GET", "/v2/transactions/search", RequestOptions{})
		var apiErr *APIError
		if !errors.As(err, &apiErr) || apiErr.ErrorCode != code || apiErr.RetryAfter != 3600 {
			t.Errorf("%s: err = %v", code, err)
		}
		if *hits != 1 {
			t.Errorf("%s: sent %d times, want 1", code, *hits)
		}
	}
}

func TestDo_CacheHitFillsOut(t *testing.T) {
	srv, hits := scriptedServer(t, answer{200, `{"name":"Main"}`})
	c := newTestClient(t, srv, func(o *Options) { o.Cache = NewLRUCache(8) })
	for i := 0; i < 2; i++ {
		var out struct {
			Name string `json:"name"`
		}
		_, err := c.Do(context.Background(), "GET", "/v2/accounts", RequestOptions{CacheTTL: time.Minute, Out: &out})
		if err != nil {
			t.Fatalf("Do: %v", err)
		}
		if out.Name != "Main" {
			t.Errorf("read %d: name = %q, want Main", i+1, out.Name)
		}
	}
	if *hits != 1 {
		t.Errorf("sent %d times, want 1", *hits)
	}
}

// recordingCache keeps the keys it is given.
type recordingCache struct {
	*LRUCache
	keys []string
}

func (c *recordingCache) Set(key string, value CachedResponse) {
	c.keys = append(c.keys, key)
	c.LRUCache.Set(key, value)
}

func TestDo_CacheIsSeparatePerAPIKeyAndBaseURL(t *testing.T) {
	shared := &recordingCache{LRUCache: NewLRUCache(8)}
	srv, hits := scriptedServer(t, answer{200, `first`}, answer{200, `second`}, answer{200, `third`})
	read := func(key, base string) string {
		c := newTestClient(t, srv, func(o *Options) { o.Cache = shared; o.APIKey = key; o.BaseURL = srv.URL + base })
		resp, err := c.Do(context.Background(), "GET", "/v2/accounts", RequestOptions{CacheTTL: time.Minute})
		if err != nil {
			t.Fatalf("Do: %v", err)
		}
		return string(resp.Body)
	}
	for _, tc := range []struct{ key, base, want string }{
		{"sk_first_tail", "", "first"},
		{"sk_second_tail", "", "second"},
		{"sk_first_tail", "/other", "third"},
		{"sk_first_tail", "", "first"},
	} {
		if got := read(tc.key, tc.base); got != tc.want {
			t.Errorf("%s%s read %q, want %q", tc.key, tc.base, got, tc.want)
		}
	}
	if *hits != 3 {
		t.Errorf("sent %d times, want 3", *hits)
	}
	for _, key := range shared.keys {
		if strings.Contains(key, "tail") {
			t.Errorf("cache key %q holds the API key", key)
		}
	}
}

func TestDo_ContentTypeWithoutABody(t *testing.T) {
	for _, method := range []string{"POST", "DELETE"} {
		var got string
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			got = r.Header.Get("Content-Type")
			_, _ = io.WriteString(w, `{}`)
		}))
		c := newTestClient(t, srv)
		if _, err := c.Do(context.Background(), method, "/v2/accounts/a1/sync", RequestOptions{}); err != nil {
			t.Fatalf("Do: %v", err)
		}
		if got != "application/json" {
			t.Errorf("%s: content-type = %q", method, got)
		}
		srv.Close()
	}
}

func TestDo_TimeoutWhileReadingTheBody(t *testing.T) {
	release := make(chan struct{})
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		_, _ = io.WriteString(w, `{"accounts":[`)
		_ = http.NewResponseController(w).Flush()
		<-release
	}))
	defer srv.Close()
	defer close(release)
	c := newTestClient(t, srv, func(o *Options) { o.RetryPolicy.MaxAttempts = 1 })
	ctx, cancel := context.WithTimeout(context.Background(), 50*time.Millisecond)
	defer cancel()
	_, err := c.Do(ctx, "GET", "/v2/accounts", RequestOptions{})
	if !errors.Is(err, ErrTimeout) {
		t.Errorf("err = %v, want ErrTimeout", err)
	}
}

// roundTripper answers without a network and keeps the deadline of the request.
type roundTripper struct{ bounded bool }

func (r *roundTripper) RoundTrip(req *http.Request) (*http.Response, error) {
	_, r.bounded = req.Context().Deadline()
	return &http.Response{StatusCode: 200, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(`{}`))}, nil
}

func TestDo_BoundsACallWithoutADeadline(t *testing.T) {
	for _, own := range []bool{true, false} {
		seen := &roundTripper{}
		o := Options{APIKey: "sk_test"}
		if !own {
			o.HTTPClient = &http.Client{}
		}
		c, err := NewClient(o)
		if err != nil {
			t.Fatal(err)
		}
		c.httpClient.Transport = seen
		if _, err := c.Do(context.Background(), "GET", "/v2/accounts", RequestOptions{}); err != nil {
			t.Fatalf("Do: %v", err)
		}
		if seen.bounded != own {
			t.Errorf("SDK's own client = %v: bounded = %v", own, seen.bounded)
		}
	}
}
