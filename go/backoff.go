package tesote

import (
	"math"
	"time"
)

// maxRetryAfter is the longest wait, in seconds, that the API may ask for and the
// client sits out: a window of its rate limit. After a longer one the error is
// returned at once, with RetryAfter.
const maxRetryAfter = 60

// backoff computes the delay before the next retry. retryAfter (seconds) wins
// when set; otherwise full-jitter exponential backoff capped at MaxDelay.
func (c *Client) backoff(attempt int, retryAfter float64) time.Duration {
	if retryAfter > 0 {
		return time.Duration(math.Ceil(retryAfter * float64(time.Second)))
	}
	exp := time.Duration(math.Min(float64(c.retry.MaxDelay), float64(c.retry.BaseDelay)*math.Pow(2, float64(attempt-1))))
	if exp <= 0 {
		return 0
	}
	jit := time.Duration(c.rand63() % uint64(exp))
	return jit
}
