package tesote

import (
	"bytes"
	"context"
	"crypto/rand"
	"crypto/tls"
	"errors"
	"io"
	"net"
	"net/http"
	"strconv"
	"strings"
	"time"
)

// secureUint63 returns a non-negative 63-bit value from crypto/rand.
func secureUint63() uint64 {
	var b [8]byte
	if _, err := rand.Read(b[:]); err != nil {
		// why: rand.Read on Linux backs onto getrandom; failure is exceptional. Fall
		// back to a deterministic value rather than panicking.
		return 0
	}
	v := uint64(0)
	for _, c := range b {
		v = (v << 8) | uint64(c)
	}
	return v &^ (1 << 63)
}

// ctxSleep is the default Sleep implementation: respects context cancellation.
func ctxSleep(ctx context.Context, d time.Duration) error {
	if d <= 0 {
		return nil
	}
	t := time.NewTimer(d)
	defer t.Stop()
	select {
	case <-ctx.Done():
		return ctx.Err()
	case <-t.C:
		return nil
	}
}

func atoiHeader(h http.Header, name string) (int, bool) {
	v := h.Get(name)
	if v == "" {
		return 0, false
	}
	n, err := strconv.Atoi(strings.TrimSpace(v))
	if err != nil {
		return 0, false
	}
	return n, true
}

func isRetryableStatus(status int) bool {
	switch status {
	case http.StatusTooManyRequests,
		http.StatusBadGateway,
		http.StatusServiceUnavailable,
		http.StatusGatewayTimeout:
		return true
	}
	return false
}

func setAttempts(err error, n int) {
	var apiErr *APIError
	if errors.As(err, &apiErr) {
		apiErr.Attempts = n
	}
}

func classifyTransportError(err error, op string, summary RequestSummary, attempt int) error {
	base := &TransportError{
		Op:             op,
		Message:        err.Error(),
		RequestSummary: summary,
		Attempts:       attempt,
		Cause:          err,
	}
	var tlsErr *tls.RecordHeaderError
	if errors.As(err, &tlsErr) {
		return &TLSError{TransportError: base}
	}
	if strings.Contains(strings.ToLower(err.Error()), "tls") || strings.Contains(strings.ToLower(err.Error()), "x509") {
		return &TLSError{TransportError: base}
	}
	var netErr net.Error
	if errors.As(err, &netErr) && netErr.Timeout() {
		return &TimeoutError{TransportError: base}
	}
	if errors.Is(err, context.DeadlineExceeded) {
		return &TimeoutError{TransportError: base}
	}
	return &NetworkError{TransportError: base}
}

// shouldRetry reports whether the same request may go out again after err.
// mayRepeat is false for a mutation that is not safe to send twice.
func shouldRetry(err error, mayRepeat bool) bool {
	// why: neither clears within a backoff -- a query too heavy for the server,
	// and the per-account sync limit
	if errors.Is(err, ErrQueryTimeout) || errors.Is(err, ErrSyncRateLimitExceeded) {
		return false
	}
	var apiErr *APIError
	if errors.As(err, &apiErr) {
		return isRetryableStatus(apiErr.HTTPStatus) && apiErr.RetryAfter <= maxRetryAfter &&
			(mayRepeat || apiErr.HTTPStatus == http.StatusTooManyRequests)
	}
	return mayRepeat && (errors.Is(err, ErrTimeout) || errors.Is(err, ErrNetwork))
}

func readAll(r io.Reader) ([]byte, error) {
	var buf bytes.Buffer
	_, err := buf.ReadFrom(r)
	return buf.Bytes(), err
}
