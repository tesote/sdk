package tesote

import (
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"net/http"
	"strconv"
	"strings"
)

// envelope mirrors the API error envelope shape.
type envelope struct {
	Error      string      `json:"error"`
	ErrorCode  string      `json:"error_code"`
	ErrorID    string      `json:"error_id"`
	RetryAfter json.Number `json:"retry_after"`
}

func readEnvelope(body []byte) envelope {
	var env envelope
	// why: best-effort parse; non-JSON bodies fall through to status-based dispatch.
	_ = json.Unmarshal(body, &env)
	return env
}

// retryAfter is how many seconds the API asks to wait: the header, or else the body
// says. It is 0 when neither does.
func retryAfter(header http.Header, env envelope) float64 {
	if fromHeader := seconds(header.Get("Retry-After")); fromHeader > 0 {
		return fromHeader
	}
	return seconds(env.RetryAfter.String())
}

// MapAPIError dispatches a non-2xx response into the narrowest typed error.
// It expects the response body to already be drained into body.
func MapAPIError(resp *http.Response, body []byte, summary RequestSummary) error {
	env := readEnvelope(body)
	requestID := resp.Header.Get("X-Request-Id")

	message := env.Error
	if message == "" {
		message = http.StatusText(resp.StatusCode)
		if message == "" {
			message = fmt.Sprintf("HTTP %d", resp.StatusCode)
		}
	}

	base := &APIError{
		ErrorCode:      env.ErrorCode,
		Message:        message,
		HTTPStatus:     resp.StatusCode,
		RequestID:      requestID,
		ErrorID:        env.ErrorID,
		RetryAfter:     int(math.Ceil(retryAfter(resp.Header, env))),
		ResponseBody:   string(body),
		RequestSummary: summary,
		Attempts:       1,
	}
	if base.ErrorCode == "" {
		base.ErrorCode = fallbackCode(resp.StatusCode)
	}

	return wrapTyped(base)
}

// wrapTyped picks the narrowest *APIError subtype based on error_code, with
// HTTP-status fallback when the server omits or sends an unknown code.
func wrapTyped(base *APIError) error {
	switch base.ErrorCode {
	case "UNAUTHORIZED":
		return &UnauthorizedError{APIError: base}
	case "API_KEY_REVOKED":
		return &APIKeyRevokedError{APIError: base}
	case "WORKSPACE_SUSPENDED":
		return &WorkspaceSuspendedError{APIError: base}
	case "ACCOUNT_DISABLED":
		return &AccountDisabledError{APIError: base}
	case "HISTORY_SYNC_FORBIDDEN":
		return &HistorySyncForbiddenError{APIError: base}
	case "MUTATION_CONFLICT":
		return &MutationDuringPaginationError{APIError: base}
	case "UNPROCESSABLE_CONTENT":
		return &UnprocessableContentError{APIError: base}
	case "INVALID_DATE_RANGE":
		return &InvalidDateRangeError{APIError: base}
	case "RATE_LIMIT_EXCEEDED":
		return &RateLimitExceededError{APIError: base}
	case "ACCOUNT_NOT_FOUND":
		return &AccountNotFoundError{APIError: base}
	case "TRANSACTION_NOT_FOUND":
		return &TransactionNotFoundError{APIError: base}
	case "SYNC_SESSION_NOT_FOUND":
		return &SyncSessionNotFoundError{APIError: base}
	case "PAYMENT_METHOD_NOT_FOUND":
		return &PaymentMethodNotFoundError{APIError: base}
	case "TRANSACTION_ORDER_NOT_FOUND":
		return &TransactionOrderNotFoundError{APIError: base}
	case "BATCH_NOT_FOUND":
		return &BatchNotFoundError{APIError: base}
	case "BANK_CONNECTION_NOT_FOUND":
		return &BankConnectionNotFoundError{APIError: base}
	case "INVALID_CURSOR":
		return &InvalidCursorError{APIError: base}
	case "INVALID_COUNT":
		return &InvalidCountError{APIError: base}
	case "INVALID_LIMIT":
		return &InvalidLimitError{APIError: base}
	case "INVALID_QUERY":
		return &InvalidQueryError{APIError: base}
	case "MISSING_DATE_RANGE":
		return &MissingDateRangeError{APIError: base}
	case "SYNC_IN_PROGRESS":
		return &SyncInProgressError{APIError: base}
	case "SYNC_RATE_LIMIT_EXCEEDED":
		return &SyncRateLimitExceededError{APIError: base}
	case "BANK_UNDER_MAINTENANCE":
		return &BankUnderMaintenanceError{APIError: base}
	case "VALIDATION_ERROR":
		return &ValidationError{APIError: base}
	case "INVALID_ORDER_STATE":
		return &InvalidOrderStateError{APIError: base}
	case "BANK_SUBMISSION_ERROR":
		return &BankSubmissionError{APIError: base}
	case "BATCH_VALIDATION_ERROR":
		return &BatchValidationError{APIError: base}
	case "INTERNAL_ERROR":
		return &InternalError{APIError: base}
	case "QUERY_TIMEOUT":
		return &QueryTimeoutError{APIError: base}
	case "FORBIDDEN_ACCOUNT_SCOPE":
		return &ForbiddenAccountScopeError{APIError: base}
	case "FORBIDDEN_ACTION_SCOPE":
		return &ForbiddenActionScopeError{APIError: base}
	case "INVALID_STATUS":
		return &InvalidStatusError{APIError: base}
	case "ACCOUNT_NOT_SYNCABLE":
		return &AccountNotSyncableError{APIError: base}
	}
	switch base.HTTPStatus {
	case http.StatusUnauthorized:
		return &UnauthorizedError{APIError: base}
	case http.StatusConflict:
		return &MutationDuringPaginationError{APIError: base}
	case http.StatusUnprocessableEntity:
		return &UnprocessableContentError{APIError: base}
	case http.StatusTooManyRequests:
		return &RateLimitExceededError{APIError: base}
	case http.StatusServiceUnavailable:
		return &ServiceUnavailableError{APIError: base}
	}
	return base
}

// seconds reads a number of seconds. It is 0 for text that is not a positive
// number, and the largest int32 for one that is larger.
func seconds(text string) float64 {
	n, err := strconv.ParseFloat(strings.TrimSpace(text), 64)
	if (err != nil && !errors.Is(err, strconv.ErrRange)) || !(n > 0) {
		return 0
	}
	return math.Min(n, math.MaxInt32)
}

func fallbackCode(status int) string {
	switch status {
	case http.StatusBadRequest:
		return "VALIDATION_ERROR"
	case http.StatusUnauthorized:
		return "UNAUTHORIZED"
	case http.StatusForbidden:
		return "FORBIDDEN"
	case http.StatusNotFound:
		return "NOT_FOUND"
	case http.StatusConflict:
		return "MUTATION_CONFLICT"
	case http.StatusUnprocessableEntity:
		return "UNPROCESSABLE_CONTENT"
	case http.StatusTooManyRequests:
		return "RATE_LIMIT_EXCEEDED"
	case http.StatusInternalServerError:
		return "INTERNAL_ERROR"
	case http.StatusServiceUnavailable:
		return "SERVICE_UNAVAILABLE"
	}
	return fmt.Sprintf("HTTP_%d", status)
}
