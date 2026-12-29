package api

// answers has the keys each JSON answer must have. Without one of them it is not
// the answer the SDK reads: decoded, it would look empty. How a key says what its
// value is, is written at tesote.RequestOptions. bin/check_parity.py compares the
// keys with the API description in spec/.
var answers = map[string][]string{
	"GET /status":                   {"status"},
	"GET /whoami":                   {"client{}"},
	"GET /v1/accounts":              {"accounts[]", "pagination.total_pages"},
	"GET /v1/accounts/{account_id}": {"account{}"},
	"GET /v1/accounts/{account_id}/transactions":               {"transactions[]", "pagination.has_more"},
	"GET /v1/transactions/{transaction_id}":                    {"transaction{}"},
	"GET /v2/status":                                           {"status"},
	"GET /v2/whoami":                                           {"client{}"},
	"GET /v2/accounts":                                         {"accounts[]", "pagination.total_pages"},
	"GET /v2/accounts/{account_id}":                            {"account{}"},
	"POST /v2/accounts/{account_id}/sync":                      {"sync_session_id"},
	"GET /v2/accounts/{account_id}/transactions":               {"transactions[]", "pagination.has_more"},
	"POST /v2/accounts/{account_id}/transactions/sync":         {"added[]", "modified[]", "removed[]", "has_more"},
	"GET /v2/accounts/{account_id}/sync_sessions":              {"sessions[]"},
	"GET /v2/accounts/{account_id}/sync_sessions/{session_id}": {"id"},
	"POST /v2/transactions/sync":                               {"added[]", "modified[]", "removed[]", "has_more"},
	"POST /v2/transactions/bulk":                               {"results[].account_id", "results[].transactions[]", "results[].pagination.per_page#"},
	"GET /v2/transactions/search":                              {"transactions[]", "pagination.total_count"},
	"GET /v2/transactions/{transaction_id}":                    {"transaction{}"},
}
