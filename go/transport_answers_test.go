package tesote

import (
	"context"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"
	"time"
)

func TestDo_CacheIsSeparatePerCredentialSent(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_, _ = io.WriteString(w, r.Header.Get("Authorization"))
	}))
	defer srv.Close()
	c := newTestClient(t, srv, func(o *Options) { o.APIKey = "sk_own"; o.Cache = NewLRUCache(8) })
	for _, tc := range []struct {
		headers map[string]string
		want    string
	}{
		{nil, "Bearer sk_own"},
		{map[string]string{"Authorization": "Bearer sk_first"}, "Bearer sk_first"},
		{map[string]string{"authorization": "Bearer sk_second"}, "Bearer sk_second"},
		{map[string]string{"AUTHORIZATION": "Bearer sk_first"}, "Bearer sk_first"},
		{nil, "Bearer sk_own"},
	} {
		resp, err := c.Do(context.Background(), "GET", "/v2/accounts", RequestOptions{CacheTTL: time.Minute, ExtraHeaders: tc.headers})
		if err != nil {
			t.Fatalf("Do: %v", err)
		}
		if got := string(resp.Body); got != tc.want {
			t.Errorf("%v read the answer of %q, want %q", tc.headers, got, tc.want)
		}
	}
}

func TestDo_ALongRetryAfterIsNotWaitedFor(t *testing.T) {
	for name, tc := range map[string]struct {
		header, body string
		waits        []time.Duration
	}{
		"a rate-limit window":     {"60", `{}`, []time.Duration{time.Minute}},
		"longer":                  {"61", `{}`, nil},
		"longer, in the body":     {"", `{"retry_after":3600}`, nil},
		"longer than any int":     {"99999999999999999999", `{}`, nil},
		"the same, in the body":   {"", `{"retry_after":99999999999999999999}`, nil},
		"part of a second":        {"", `{"retry_after":1.5}`, []time.Duration{1500 * time.Millisecond}},
		"less than a second":      {"0.9", `{}`, []time.Duration{900 * time.Millisecond}},
		"not a number of seconds": {"soon", `{}`, []time.Duration{0}},
	} {
		var hits int32
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			if atomic.AddInt32(&hits, 1) > 1 {
				return
			}
			if tc.header != "" {
				w.Header().Set("Retry-After", tc.header)
			}
			w.WriteHeader(429)
			_, _ = io.WriteString(w, tc.body)
		}))
		var waits []time.Duration
		c := newTestClient(t, srv, func(o *Options) {
			o.Sleep = func(_ context.Context, d time.Duration) error { waits = append(waits, d); return nil }
		})
		_, err := c.Do(context.Background(), "GET", "/v2/accounts", RequestOptions{})
		srv.Close()
		if len(waits) != len(tc.waits) || len(waits) == 1 && waits[0] != tc.waits[0] {
			t.Errorf("%s: waited %v, want %v", name, waits, tc.waits)
		}
		var limited *RateLimitExceededError
		if want := tc.waits == nil; errors.As(err, &limited) != want {
			t.Errorf("%s: err = %v, want the rate-limit error: %v", name, err, want)
		}
	}
}

// net/http sends a request again by itself when a kept-alive connection drops before the answer.
func TestDo_AMutationGoesOverADroppedConnectionOnce(t *testing.T) {
	for name, body := range map[string]any{"a body": map[string]int{"count": 1}, "no body": nil} {
		var posts int32
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			_, _ = io.Copy(io.Discard, r.Body)
			if r.Method == http.MethodPost {
				atomic.AddInt32(&posts, 1)
				panic(http.ErrAbortHandler)
			}
			_, _ = io.WriteString(w, `{}`)
		}))
		c := newTestClient(t, srv)
		if _, err := c.Do(context.Background(), "GET", "/status", RequestOptions{}); err != nil {
			t.Fatalf("Do: %v", err)
		}
		_, err := c.Do(context.Background(), "POST", "/v2/accounts/a1/sync", RequestOptions{Body: body})
		srv.Close()
		if !errors.Is(err, ErrNetwork) {
			t.Errorf("%s: err = %v, want ErrNetwork", name, err)
		}
		if n := atomic.LoadInt32(&posts); n != 1 {
			t.Errorf("%s: the server got it %d times, want 1", name, n)
		}
	}
}

func TestDo_RetryAfterOfAnErrorIsWholeSeconds(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Retry-After", "0.9")
		w.WriteHeader(422)
	}))
	defer srv.Close()
	var apiErr *APIError
	_, err := newTestClient(t, srv).Do(context.Background(), "GET", "/v2/accounts", RequestOptions{})
	if !errors.As(err, &apiErr) || apiErr.RetryAfter != 1 {
		t.Errorf("err = %+v, want RetryAfter 1", apiErr)
	}
}
