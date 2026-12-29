package tesote

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"runtime"
	"strings"
	"sync"
	"time"
)

// DefaultBaseURL is the production API root.
const DefaultBaseURL = "https://equipo.tesote.com/api"

// DefaultTimeout bounds one attempt, the reading of the body included, when the
// context has no deadline. It applies to the SDK's own HTTP client only: a client
// given as Options.HTTPClient keeps its own Timeout, which by default is none.
const DefaultTimeout = 30 * time.Second

// Client is the single HTTP-touching component of the SDK. It is safe for
// concurrent use across goroutines and across all V*Client wrappers.
type Client struct {
	apiKey     string
	baseURL    string
	userAgent  string
	httpClient *http.Client
	// ownsHTTPClient is false when the caller brought the client, and its timeout.
	ownsHTTPClient bool
	retry          RetryPolicy
	cache          CacheBackend
	logger         Logger
	now            func() time.Time
	rand63         func() uint64
	sleep          func(context.Context, time.Duration) error

	mu            sync.RWMutex
	lastRateLimit RateLimit
	hasRateLimit  bool
}

// NewClient builds a Client. Returns *ConfigError if APIKey is empty, or if
// RetryPolicy.MaxAttempts is negative.
func NewClient(opts Options) (*Client, error) {
	if strings.TrimSpace(opts.APIKey) == "" {
		return nil, &ConfigError{Field: "APIKey", Message: "must not be empty"}
	}
	base := opts.BaseURL
	if base == "" {
		base = DefaultBaseURL
	}
	base = strings.TrimRight(base, "/")
	hc := opts.HTTPClient
	if hc == nil {
		// why: zero Timeout -- the context bounds a call; see DefaultTimeout
		hc = &http.Client{}
	}
	ua := opts.UserAgent
	if ua == "" {
		ua = fmt.Sprintf("tesote-sdk-go/%s (go/%s)", Version, runtime.Version())
	}
	now := opts.Now
	if now == nil {
		now = time.Now
	}
	if opts.RetryPolicy.MaxAttempts < 0 {
		return nil, &ConfigError{Field: "RetryPolicy.MaxAttempts", Message: "must be 1 or more, or 0 for the default"}
	}
	r63 := opts.RandUint63
	if r63 == nil {
		r63 = secureUint63
	}
	sleeper := opts.Sleep
	if sleeper == nil {
		sleeper = ctxSleep
	}
	return &Client{
		apiKey:         opts.APIKey,
		baseURL:        base,
		userAgent:      ua,
		httpClient:     hc,
		ownsHTTPClient: opts.HTTPClient == nil,
		retry:          opts.RetryPolicy.normalized(),
		cache:          opts.Cache,
		logger:         opts.Logger,
		now:            now,
		rand63:         r63,
		sleep:          sleeper,
	}, nil
}

// BaseURL returns the configured base URL (without trailing slash).
func (c *Client) BaseURL() string { return c.baseURL }

// UserAgent returns the configured User-Agent string.
func (c *Client) UserAgent() string { return c.userAgent }

// LastRateLimit returns the most recently captured rate-limit headers.
// The bool is false if no response has been observed yet.
func (c *Client) LastRateLimit() (RateLimit, bool) {
	c.mu.RLock()
	defer c.mu.RUnlock()
	return c.lastRateLimit, c.hasRateLimit
}

func (c *Client) captureRateLimit(h http.Header) {
	limit, lOK := atoiHeader(h, "X-RateLimit-Limit")
	remaining, rOK := atoiHeader(h, "X-RateLimit-Remaining")
	reset, _ := atoiHeader(h, "X-RateLimit-Reset")
	if !lOK && !rOK {
		return
	}
	c.mu.Lock()
	c.lastRateLimit = RateLimit{Limit: limit, Remaining: remaining, Reset: reset}
	c.hasRateLimit = true
	c.mu.Unlock()
}

func (c *Client) log(ev LogEvent) {
	if c.logger == nil {
		return
	}
	defer func() { _ = recover() }() // why: a misbehaving logger must not break a request
	c.logger(ev)
}

// Do issues a request and returns the response, performing retries per the
// configured RetryPolicy. Non-2xx responses become typed errors via MapAPIError.
//
// A request goes out again after a 429, which refuses it before acting on it.
// After a timeout, a lost connection, 502, 503 or 504 the API may have acted,
// so only a read, or a request with RequestOptions.RetrySafe, goes out again.
func (c *Client) Do(ctx context.Context, method, path string, opts RequestOptions) (*Response, error) {
	if ctx == nil {
		return nil, &ConfigError{Field: "ctx", Message: "context.Context is required"}
	}
	method = strings.ToUpper(method)
	fullURL, err := c.buildURL(path, opts.Query)
	if err != nil {
		return nil, err
	}

	mutating := !isRead(method)
	idempotencyKey := opts.IdempotencyKey
	if mutating && idempotencyKey == "" {
		idempotencyKey, err = c.newIdempotencyKey()
		if err != nil {
			return nil, err
		}
	}
	call := &exchange{
		method:    method,
		url:       fullURL,
		headers:   c.headers(mutating, idempotencyKey, opts.ExtraHeaders),
		mayRepeat: !mutating || opts.RetrySafe,
		summary: RequestSummary{
			Method:        method,
			Path:          path,
			Query:         opts.Query,
			Authorization: RedactBearer(c.apiKey),
		},
	}

	key := ""
	if opts.CacheTTL > 0 && method == http.MethodGet && c.cache != nil {
		key = cacheKey(method, fullURL, call.headers)
		if cached, ok := c.cache.Get(key); ok {
			hit := &Response{
				Status:    cached.Status,
				Header:    cached.Header.Clone(),
				Body:      append([]byte(nil), cached.Body...),
				RequestID: cached.RequestID,
				Attempts:  1,
			}
			// why: an entry stored by a call that required fewer keys is no answer to this one
			if readAnswer(hit, opts, call.summary) == nil {
				return hit, nil
			}
		}
	}

	body := opts.Body
	if body == nil && !call.mayRepeat {
		// why: net/http repeats a request without a body by itself, see sendOnce
		body = struct{}{}
	}
	if body != nil {
		call.body, err = json.Marshal(body)
		if err != nil {
			return nil, &ConfigError{Field: "Body", Message: "cannot marshal: " + err.Error()}
		}
		call.summary.BodyShape = fmt.Sprintf("json/%dB", len(call.body))
	}

	resp, err := c.sendWithRetries(ctx, call)
	if err != nil {
		return nil, err
	}
	if err := readAnswer(resp, opts, call.summary); err != nil {
		return nil, err
	}
	if key != "" {
		c.cache.Set(key, CachedResponse{
			Status:    resp.Status,
			Header:    resp.Header.Clone(),
			Body:      append([]byte(nil), resp.Body...),
			RequestID: resp.RequestID,
			ExpiresAt: c.now().Add(opts.CacheTTL),
		})
	}
	return resp, nil
}

// exchange is one request as it goes over the wire, the same on every attempt.
type exchange struct {
	method, url string
	headers     http.Header
	body        []byte
	mayRepeat   bool // sending it twice changes nothing on the server
	summary     RequestSummary
}

func (c *Client) sendWithRetries(ctx context.Context, call *exchange) (*Response, error) {
	for attempt := 1; ; attempt++ {
		resp, retryAfter, err := c.sendOnce(ctx, call, attempt)
		if err == nil {
			return resp, nil
		}
		if attempt >= c.retry.MaxAttempts || !shouldRetry(err, call.mayRepeat) {
			return nil, err
		}
		if sleepErr := c.sleep(ctx, c.backoff(attempt, retryAfter)); sleepErr != nil {
			return nil, sleepErr
		}
	}
}

// sendOnce sends the request and reads the whole answer. A status that is not
// 2xx is an error, with the seconds the API asks to wait, or 0.
func (c *Client) sendOnce(ctx context.Context, call *exchange, attempt int) (*Response, float64, error) {
	if _, bounded := ctx.Deadline(); !bounded && c.ownsHTTPClient {
		var cancel context.CancelFunc
		ctx, cancel = context.WithTimeout(ctx, DefaultTimeout)
		defer cancel()
	}
	var bodyReader io.Reader
	if call.body != nil {
		bodyReader = bytes.NewReader(call.body)
	}
	req, err := http.NewRequestWithContext(ctx, call.method, call.url, bodyReader)
	if err != nil {
		return nil, 0, &ConfigError{Field: "request", Message: err.Error()}
	}
	req.Header = call.headers.Clone()
	if !call.mayRepeat {
		// why: over a kept-alive connection that drops, net/http sends a request with
		// an Idempotency-Key again by itself, unless its body cannot be read twice
		req.GetBody = nil
	}

	c.log(LogEvent{Phase: "request", Method: call.method, URL: call.url, Attempt: attempt})
	failed := func(op string, cause error) error {
		tErr := classifyTransportError(cause, op, call.summary, attempt)
		c.log(LogEvent{Phase: "error", Method: call.method, URL: call.url, Attempt: attempt, Err: tErr})
		return tErr
	}
	resp, err := c.httpClient.Do(req)
	if err != nil {
		return nil, 0, failed(call.method, err)
	}
	body, err := readAll(resp.Body)
	_ = resp.Body.Close()
	if err != nil {
		return nil, 0, failed("read body", err)
	}

	c.captureRateLimit(resp.Header)
	requestID := resp.Header.Get("X-Request-Id")
	c.log(LogEvent{Phase: "response", Method: call.method, URL: call.url, Status: resp.StatusCode, RequestID: requestID, Attempt: attempt})

	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		apiErr := MapAPIError(resp, body, call.summary)
		setAttempts(apiErr, attempt)
		return nil, retryAfter(resp.Header, readEnvelope(body)), apiErr
	}
	return &Response{Status: resp.StatusCode, Header: resp.Header, Body: body, RequestID: requestID, Attempts: attempt}, 0, nil
}

// readAnswer checks the JSON body of a success for the keys it must have, and
// fills opts.Out, if given, from it.
func readAnswer(resp *Response, opts RequestOptions, summary RequestSummary) error {
	unreadable := func(message string) error {
		return &APIError{
			ErrorCode:      "DECODE_ERROR",
			Message:        message,
			HTTPStatus:     resp.Status,
			RequestID:      resp.RequestID,
			ResponseBody:   string(resp.Body),
			RequestSummary: summary,
			Attempts:       resp.Attempts,
		}
	}
	if len(opts.RequiredKeys) > 0 {
		var answer any
		if err := json.Unmarshal(resp.Body, &answer); err != nil && len(resp.Body) > 0 {
			return unreadable(fmt.Sprintf("%s %s: the answer is not JSON: %v", summary.Method, summary.Path, err))
		}
		for _, key := range opts.RequiredKeys {
			if !hasKey(answer, strings.Split(key, ".")) {
				return unreadable(fmt.Sprintf("%s %s answered without a valid %q", summary.Method, summary.Path, key))
			}
		}
	}
	if opts.Out == nil || len(resp.Body) == 0 {
		return nil
	}
	if err := json.Unmarshal(resp.Body, opts.Out); err != nil {
		return unreadable("cannot decode response body: " + err.Error())
	}
	return nil
}

// hasKey reports whether the answer has the key at path; see RequestOptions.RequiredKeys.
func hasKey(answer any, path []string) bool {
	object, ok := answer.(map[string]any)
	if !ok {
		return false
	}
	key, rest := path[0], path[1:]
	value := object[strings.TrimRight(key, "[]{}#")]
	switch {
	case strings.HasSuffix(key, "[]"):
		list, ok := value.([]any)
		for _, entry := range list {
			if len(rest) > 0 {
				ok = ok && hasKey(entry, rest)
			} else {
				_, isObject := entry.(map[string]any)
				ok = ok && isObject
			}
		}
		return ok
	case strings.HasSuffix(key, "{}"):
		_, ok := value.(map[string]any)
		return ok
	case strings.HasSuffix(key, "#"):
		number, ok := value.(float64)
		return ok && number >= 1
	case len(rest) > 0:
		return hasKey(value, rest)
	}
	return value != nil
}
