package tesote

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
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
// context has no deadline and Options.HTTPClient is nil.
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
	// cacheScope tells the answers of one API key from those of another in a
	// shared CacheBackend, without storing a key.
	cacheScope string
	retry      RetryPolicy
	cache      CacheBackend
	logger     Logger
	now        func() time.Time
	rand63     func() uint64
	sleep      func(context.Context, time.Duration) error

	mu            sync.RWMutex
	lastRateLimit RateLimit
	hasRateLimit  bool
}

// NewClient builds a Client. Returns *ConfigError if APIKey is empty.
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
	r63 := opts.RandUint63
	if r63 == nil {
		r63 = secureUint63
	}
	sleeper := opts.Sleep
	if sleeper == nil {
		sleeper = ctxSleep
	}
	scope := sha256.Sum256([]byte(opts.APIKey))
	return &Client{
		apiKey:         opts.APIKey,
		baseURL:        base,
		userAgent:      ua,
		httpClient:     hc,
		ownsHTTPClient: opts.HTTPClient == nil,
		cacheScope:     hex.EncodeToString(scope[:]),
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

	call := &exchange{method: method, url: fullURL, headers: opts.ExtraHeaders}
	call.summary = RequestSummary{
		Method:        method,
		Path:          path,
		Query:         opts.Query,
		Authorization: RedactBearer(c.apiKey),
	}

	cacheKey := ""
	if opts.CacheTTL > 0 && method == http.MethodGet && c.cache != nil {
		cacheKey = c.cacheKey(method, fullURL)
		if cached, ok := c.cache.Get(cacheKey); ok {
			hit := &Response{
				Status:    cached.Status,
				Header:    cached.Header.Clone(),
				Body:      append([]byte(nil), cached.Body...),
				RequestID: cached.RequestID,
				Attempts:  1,
			}
			return hit, decode(hit, opts.Out, call.summary)
		}
	}

	if opts.Body != nil {
		call.body, err = json.Marshal(opts.Body)
		if err != nil {
			return nil, &ConfigError{Field: "Body", Message: "cannot marshal: " + err.Error()}
		}
		call.summary.BodyShape = fmt.Sprintf("json/%dB", len(call.body))
	}

	_, mutating := mutatingMethods[method]
	call.idempotencyKey = opts.IdempotencyKey
	if mutating && call.idempotencyKey == "" {
		call.idempotencyKey, err = c.newIdempotencyKey()
		if err != nil {
			return nil, err
		}
	}

	resp, err := c.sendWithRetries(ctx, call, !mutating || opts.RetrySafe)
	if err != nil {
		return nil, err
	}
	if err := decode(resp, opts.Out, call.summary); err != nil {
		return nil, err
	}
	if cacheKey != "" {
		c.cache.Set(cacheKey, CachedResponse{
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
	method, url    string
	headers        map[string]string
	body           []byte
	idempotencyKey string
	summary        RequestSummary
}

func (c *Client) sendWithRetries(ctx context.Context, call *exchange, mayRepeat bool) (*Response, error) {
	for attempt := 1; ; attempt++ {
		resp, err := c.sendOnce(ctx, call, attempt)
		if err == nil {
			return resp, nil
		}
		if attempt >= c.retry.MaxAttempts || !shouldRetry(err, mayRepeat) {
			return nil, err
		}
		retryAfter := 0
		var apiErr *APIError
		if errors.As(err, &apiErr) {
			retryAfter = apiErr.RetryAfter
		}
		if sleepErr := c.sleep(ctx, c.backoff(attempt, retryAfter)); sleepErr != nil {
			return nil, sleepErr
		}
	}
}

// sendOnce sends the request and reads the whole answer. A status that is not
// 2xx is an error.
func (c *Client) sendOnce(ctx context.Context, call *exchange, attempt int) (*Response, error) {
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
		return nil, &ConfigError{Field: "request", Message: err.Error()}
	}
	c.applyHeaders(req, call)

	c.log(LogEvent{Phase: "request", Method: call.method, URL: call.url, Attempt: attempt})
	failed := func(op string, cause error) error {
		tErr := classifyTransportError(cause, op, call.summary, attempt)
		c.log(LogEvent{Phase: "error", Method: call.method, URL: call.url, Attempt: attempt, Err: tErr})
		return tErr
	}
	resp, err := c.httpClient.Do(req)
	if err != nil {
		return nil, failed(call.method, err)
	}
	body, err := readAll(resp.Body)
	_ = resp.Body.Close()
	if err != nil {
		return nil, failed("read body", err)
	}

	c.captureRateLimit(resp.Header)
	requestID := resp.Header.Get("X-Request-Id")
	c.log(LogEvent{Phase: "response", Method: call.method, URL: call.url, Status: resp.StatusCode, RequestID: requestID, Attempt: attempt})

	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		apiErr := MapAPIError(resp, body, call.summary)
		setAttempts(apiErr, attempt)
		return nil, apiErr
	}
	return &Response{Status: resp.StatusCode, Header: resp.Header, Body: body, RequestID: requestID, Attempts: attempt}, nil
}

// decode fills out, if given, from the JSON body of a success.
func decode(resp *Response, out any, summary RequestSummary) error {
	if out == nil || len(resp.Body) == 0 {
		return nil
	}
	if err := json.Unmarshal(resp.Body, out); err != nil {
		return &APIError{
			ErrorCode:      "DECODE_ERROR",
			Message:        "cannot decode response body: " + err.Error(),
			HTTPStatus:     resp.Status,
			RequestID:      resp.RequestID,
			ResponseBody:   string(resp.Body),
			RequestSummary: summary,
			Attempts:       resp.Attempts,
		}
	}
	return nil
}
