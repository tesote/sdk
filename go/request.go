package tesote

import (
	"crypto/rand"
	"fmt"
	"net/http"
	"net/url"
	"sort"
	"strings"
	"time"
)

var mutatingMethods = map[string]struct{}{
	http.MethodPost:   {},
	http.MethodPut:    {},
	http.MethodPatch:  {},
	http.MethodDelete: {},
}

// RequestOptions tunes a single transport call.
type RequestOptions struct {
	Query map[string]string
	Body  any
	// IdempotencyKey is sent as a header, for tracing. The API does not
	// deduplicate by it, so it does not make a request safe to repeat.
	IdempotencyKey string
	// RetrySafe says that sending this mutation twice changes nothing on the
	// server, so it may go out again when its answer is lost. Reads always may.
	RetrySafe    bool
	CacheTTL     time.Duration
	ExtraHeaders map[string]string
	// Out, if non-nil and the response is 2xx, decodes the JSON response into it.
	Out any
}

// Response is what Do returns on success.
type Response struct {
	Status    int
	Header    http.Header
	Body      []byte
	RequestID string
	Attempts  int
}

func (c *Client) buildURL(path string, query map[string]string) (string, error) {
	if !strings.HasPrefix(path, "/") {
		path = "/" + path
	}
	full := c.baseURL + path
	if len(query) == 0 {
		return full, nil
	}
	values := url.Values{}
	keys := make([]string, 0, len(query))
	for k := range query {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	for _, k := range keys {
		values.Set(k, query[k])
	}
	if strings.Contains(full, "?") {
		return full + "&" + values.Encode(), nil
	}
	return full + "?" + values.Encode(), nil
}

func (c *Client) applyHeaders(req *http.Request, call *exchange) {
	req.Header.Set("Authorization", "Bearer "+c.apiKey)
	req.Header.Set("Accept", "application/json")
	req.Header.Set("User-Agent", c.userAgent)
	if _, isMutating := mutatingMethods[call.method]; isMutating {
		// why: the API answers 415 to a mutation without it, an empty one included
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("Idempotency-Key", call.idempotencyKey)
	}
	for k, v := range call.headers {
		req.Header.Set(k, v)
	}
}

func (c *Client) cacheKey(method, fullURL string) string {
	// why: the URL holds the base URL and the sorted query from buildURL
	return method + " " + fullURL + " " + c.cacheScope
}

func (c *Client) newIdempotencyKey() (string, error) {
	var b [16]byte
	if _, err := rand.Read(b[:]); err != nil {
		return "", &ConfigError{Field: "idempotencyKey", Message: "rand.Read: " + err.Error()}
	}
	// RFC 4122 v4
	b[6] = (b[6] & 0x0f) | 0x40
	b[8] = (b[8] & 0x3f) | 0x80
	return fmt.Sprintf("%08x-%04x-%04x-%04x-%012x", b[0:4], b[4:6], b[6:8], b[8:10], b[10:16]), nil
}
