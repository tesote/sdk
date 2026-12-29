// Package api holds every operation the SDK calls and every parameter name it
// may send with it.
package api

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/url"
	"regexp"
	"strings"
	"time"

	tesote "github.com/tesote/sdk/go"
)

// operations is compared by bin/check_parity.py with the API description in
// spec/. Call sends nothing that is not in it.
var operations = map[string][]string{
	"GET /status":                   {},
	"GET /whoami":                   {},
	"GET /v1/accounts":              {"page", "per_page", "sort", "include"},
	"GET /v1/accounts/{account_id}": {},
	"GET /v1/accounts/{account_id}/transactions": {
		"start_date", "end_date", "scope", "page", "per_page",
		"transactions_after_id", "transactions_before_id",
	},
	"GET /v1/transactions/{transaction_id}": {},
	"GET /v2/status":                        {},
	"GET /v2/whoami":                        {},
	"GET /v2/accounts":                      {"page", "per_page", "sort", "include"},
	"GET /v2/accounts/{account_id}":         {},
	"POST /v2/accounts/{account_id}/sync":   {},
	"GET /v2/accounts/{account_id}/transactions": {
		"start_date", "end_date", "scope", "page", "per_page",
		"transactions_after_id", "transactions_before_id",
		"transaction_date_after", "transaction_date_before", "created_after", "updated_after",
		"amount_min", "amount_max", "amount", "status", "category_id", "counterparty_id",
		"q", "type", "reference_code", "external_service_id",
	},
	"GET /v2/accounts/{account_id}/transactions/export": {
		"format", "bom", "start_date", "end_date",
		"transaction_date_after", "transaction_date_before", "created_after", "updated_after",
		"amount_min", "amount_max", "amount", "status", "category_id", "counterparty_id",
		"q", "type", "reference_code", "external_service_id",
	},
	"POST /v2/accounts/{account_id}/transactions/sync":         {"count", "cursor"},
	"GET /v2/accounts/{account_id}/sync_sessions":              {"status", "limit", "offset"},
	"GET /v2/accounts/{account_id}/sync_sessions/{session_id}": {},
	"POST /v2/transactions/sync":                               {"tesote_account_id", "count", "cursor"},
	"POST /v2/transactions/bulk":                               {"account_ids", "page", "per_page", "start_date", "end_date"},
	"GET /v2/transactions/search": {
		"q", "tesote_account_id", "page", "per_page", "start_date", "end_date",
		"transaction_date_after", "transaction_date_before", "created_after", "updated_after",
		"amount_min", "amount_max", "amount", "status", "category_id", "counterparty_id",
		"type", "reference_code", "external_service_id",
	},
	"GET /v2/transactions/{transaction_id}": {},
}

// Params are the parameters of one call. The setters leave out a zero value.
type Params map[string]any

// Text sets a parameter unless it is empty.
func (p Params) Text(name, value string) {
	if value != "" {
		p[name] = value
	}
}

// Number sets a parameter unless it is zero.
func (p Params) Number(name string, value int) {
	if value != 0 {
		p[name] = value
	}
}

// Options tunes one call.
type Options struct {
	// Params go in the query of a GET, in the body of anything else.
	Params Params
	// Expects is the key a JSON answer must have; Out is decoded from the answer.
	Expects        string
	Out            any
	CacheTTL       time.Duration
	RetrySafe      bool
	IdempotencyKey string
}

var placeholder = regexp.MustCompile(`\{\w+\}`)

// Call sends an operation, with ids for its path in order. It returns a
// *tesote.ConfigError, and sends nothing, for a parameter the API does not have.
func Call(ctx context.Context, client *tesote.Client, operation string, opts Options, ids ...string) (*tesote.Response, error) {
	method, path, _ := strings.Cut(operation, " ")
	for name := range opts.Params {
		if !has(operations[operation], name) {
			return nil, &tesote.ConfigError{Field: name, Message: operation + " has no such parameter; the API would ignore it"}
		}
	}
	for _, id := range ids {
		slot := placeholder.FindStringIndex(path)
		if id == "" {
			return nil, &tesote.ConfigError{Field: strings.Trim(path[slot[0]:slot[1]], "{}"), Message: "is required"}
		}
		path = path[:slot[0]] + url.PathEscape(id) + path[slot[1]:]
	}

	request := tesote.RequestOptions{
		Out:            opts.Out,
		CacheTTL:       opts.CacheTTL,
		RetrySafe:      opts.RetrySafe,
		IdempotencyKey: opts.IdempotencyKey,
	}
	if method == http.MethodGet {
		request.Query = make(map[string]string, len(opts.Params))
		for name, value := range opts.Params {
			request.Query[name] = fmt.Sprint(value)
		}
	} else if opts.Params != nil {
		request.Body = opts.Params
	} else {
		request.Body = Params{}
	}
	resp, err := client.Do(ctx, method, path, request)
	if err != nil {
		return nil, err
	}
	if opts.Expects != "" {
		return resp, expect(operation, resp, opts.Expects)
	}
	return resp, nil
}

// expect refuses an answer without its key: decoded, it would look empty.
func expect(operation string, resp *tesote.Response, key string) error {
	var answer map[string]json.RawMessage
	err := json.Unmarshal(resp.Body, &answer)
	if value, ok := answer[key]; err == nil && ok && string(value) != "null" {
		return nil
	}
	return &tesote.APIError{
		ErrorCode:    "DECODE_ERROR",
		Message:      fmt.Sprintf("%s answered without %q", operation, key),
		HTTPStatus:   resp.Status,
		RequestID:    resp.RequestID,
		ResponseBody: string(resp.Body),
		Attempts:     resp.Attempts,
	}
}

const defaultPerPage = 50

// Page gives limit and offset as the page and per_page the API reads. It returns
// a *tesote.ConfigError when they do not name exactly one page.
func (p Params) Page(limit, offset, maxPerPage int) error {
	if limit == 0 && offset == 0 {
		return nil
	}
	if p["page"] != nil || p["per_page"] != nil {
		return &tesote.ConfigError{Field: "Limit", Message: "give Page and PerPage, or Limit and Offset, not both"}
	}
	if limit == 0 {
		limit = defaultPerPage
	}
	if limit < 1 || limit > maxPerPage {
		return &tesote.ConfigError{Field: "Limit", Message: fmt.Sprintf("must be from 1 to %d", maxPerPage)}
	}
	if offset < 0 || offset%limit != 0 {
		return &tesote.ConfigError{Field: "Offset", Message: fmt.Sprintf("must be a multiple of Limit (%d): the API pages by page", limit)}
	}
	p["per_page"], p["page"] = limit, offset/limit+1
	return nil
}

func has(names []string, name string) bool {
	for _, n := range names {
		if n == name {
			return true
		}
	}
	return false
}
