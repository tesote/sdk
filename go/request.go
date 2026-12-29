package tesote

import (
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"net/http"
	"net/url"
	"sort"
	"strings"
	"time"
)

// isRead reports whether the method changes nothing on the server. Any other
// method, an unknown one included, is taken to change something.
func isRead(method string) bool {
	return method == http.MethodGet || method == http.MethodHead
}

// RequestOptions tunes a single transport call.
type RequestOptions struct {
	Query map[string]string
	// Body is sent as JSON. A mutation without one sends an empty object.
	Body any
	// IdempotencyKey is sent as a header, for tracing. The API does not
	// deduplicate by it, so it does not make a request safe to repeat.
	IdempotencyKey string
	CacheTTL       time.Duration
	// ExtraHeaders replace the headers of the same name that the SDK sets.
	ExtraHeaders map[string]string
	// Out, if non-nil and the response is 2xx, decodes the JSON response into it.
	Out any
	// RetrySafe says that sending this mutation twice changes nothing on the
	// server, so it may go out again when its answer is lost. A GET or a HEAD
	// always may.
	RetrySafe bool
	// RequiredKeys are the keys the answer must have, and not as null. With them
	// the body has to be JSON, whatever media type the answer names. An answer
	// without one is an error and is not cached. "results[]" is a list of objects,
	// "account{}" an object, "per_page#" a number of 1 or more, and
	// "results[].account_id" the key account_id of every entry of results.
	RequiredKeys []string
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

// headers are what the request sends, the same on every attempt.
func (c *Client) headers(mutating bool, idempotencyKey string, extra map[string]string) http.Header {
	h := http.Header{}
	h.Set("Authorization", "Bearer "+c.apiKey)
	h.Set("Accept", "application/json")
	h.Set("User-Agent", c.userAgent)
	if mutating {
		// why: the API answers 415 to a mutation without it, an empty one included
		h.Set("Content-Type", "application/json")
		h.Set("Idempotency-Key", idempotencyKey)
	}
	for k, v := range extra {
		h.Set(k, v)
	}
	return h
}

// cacheKey tells the answers of one credential from those of another in a shared
// CacheBackend, without storing a credential.
func cacheKey(method, fullURL string, headers http.Header) string {
	scope := sha256.Sum256([]byte(headers.Get("Authorization")))
	// why: the URL holds the base URL and the sorted query from buildURL
	return method + " " + fullURL + " " + hex.EncodeToString(scope[:])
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
