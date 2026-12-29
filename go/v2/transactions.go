package v2

import (
	"bytes"
	"context"
	"strings"
	"time"

	tesote "github.com/tesote/sdk/go"
	"github.com/tesote/sdk/go/internal/api"
)

// Rows per page the API gives at most, per operation.
const (
	searchMaxPerPage = 250
	bulkMaxPerPage   = 1000
)

// TransactionsService groups v2 transaction endpoints.
type TransactionsService struct {
	client *tesote.Client
}

// TransactionsFilter holds the shared filter parameters for v2 transaction
// queries. A search has no Scope and no cursors; an export has neither, nor
// Page and PerPage. Setting one of those there returns a *tesote.ConfigError.
type TransactionsFilter struct {
	StartDate             string
	EndDate               string
	Scope                 string
	Page                  int
	PerPage               int
	TransactionsAfterID   string
	TransactionsBeforeID  string
	TransactionDateAfter  string
	TransactionDateBefore string
	CreatedAfter          string
	UpdatedAfter          string
	AmountMin             string
	AmountMax             string
	Amount                string
	Status                string
	CategoryID            string
	CounterpartyID        string
	Q                     string
	Type                  string
	ReferenceCode         string
	// ExternalServiceID is the bank's own reference; it matches the whole value.
	ExternalServiceID string
}

func (f TransactionsFilter) params() api.Params {
	p := api.Params{}
	p.Text("start_date", f.StartDate)
	p.Text("end_date", f.EndDate)
	p.Text("scope", f.Scope)
	p.Number("page", f.Page)
	p.Number("per_page", f.PerPage)
	p.Text("transactions_after_id", f.TransactionsAfterID)
	p.Text("transactions_before_id", f.TransactionsBeforeID)
	p.Text("transaction_date_after", f.TransactionDateAfter)
	p.Text("transaction_date_before", f.TransactionDateBefore)
	p.Text("created_after", f.CreatedAfter)
	p.Text("updated_after", f.UpdatedAfter)
	p.Text("amount_min", f.AmountMin)
	p.Text("amount_max", f.AmountMax)
	p.Text("amount", f.Amount)
	p.Text("status", f.Status)
	p.Text("category_id", f.CategoryID)
	p.Text("counterparty_id", f.CounterpartyID)
	p.Text("q", f.Q)
	p.Text("type", f.Type)
	p.Text("reference_code", f.ReferenceCode)
	p.Text("external_service_id", f.ExternalServiceID)
	return p
}

// ListForAccount lists transactions for an account. GET /v2/accounts/{id}/transactions.
//
// To read every page, follow Pagination.AfterID with TransactionsAfterID while
// HasMore. With only TransactionsBeforeID a page goes backwards, newest first:
// follow Pagination.BeforeID.
func (s *TransactionsService) ListForAccount(ctx context.Context, accountID string, filter TransactionsFilter) (*tesote.TransactionListResponse, error) {
	out := &tesote.TransactionListResponse{}
	_, err := api.Call(ctx, s.client, "GET /v2/accounts/{account_id}/transactions", api.Options{
		Params:   filter.params(),
		Out:      out,
		CacheTTL: time.Minute,
	}, accountID)
	if err != nil {
		return nil, err
	}
	return out, nil
}

// Get fetches a single transaction. GET /v2/transactions/{id}.
func (s *TransactionsService) Get(ctx context.Context, id string) (*tesote.Transaction, error) {
	var out struct {
		Transaction *tesote.Transaction `json:"transaction"`
	}
	_, err := api.Call(ctx, s.client, "GET /v2/transactions/{transaction_id}", api.Options{
		Out:      &out,
		CacheTTL: 5 * time.Minute,
	}, id)
	if err != nil {
		return nil, err
	}
	return out.Transaction, nil
}

// ExportFormat is the wire enum for /v2/accounts/{id}/transactions/export `format`.
type ExportFormat string

// Supported export formats.
const (
	ExportFormatCSV  ExportFormat = "csv"
	ExportFormatJSON ExportFormat = "json"
)

// ExportOptions tunes GET /v2/accounts/{id}/transactions/export.
type ExportOptions struct {
	Filter TransactionsFilter
	Format ExportFormat
	// BOM starts a CSV with a byte order mark, for spreadsheet programs.
	BOM bool
}

// ExportResult is the raw export payload (CSV or pretty JSON bytes).
type ExportResult struct {
	Body        []byte
	ContentType string
	Filename    string
}

// Export downloads transactions as CSV or JSON.
// GET /v2/accounts/{id}/transactions/export. Returns the raw payload bytes.
func (s *TransactionsService) Export(ctx context.Context, accountID string, opts ExportOptions) (*ExportResult, error) {
	params := opts.Filter.params()
	params.Text("format", string(opts.Format))
	if opts.BOM {
		params["bom"] = true
	}
	resp, err := api.Call(ctx, s.client, "GET /v2/accounts/{account_id}/transactions/export", api.Options{Params: params}, accountID)
	if err != nil {
		return nil, err
	}
	res := &ExportResult{
		Body:        append([]byte(nil), resp.Body...),
		ContentType: resp.Header.Get("Content-Type"),
	}
	if cd := resp.Header.Get("Content-Disposition"); cd != "" {
		// why: extract filename from Content-Disposition without bringing in mime/multipart.
		res.Filename = parseFilename(cd)
	}
	return res, nil
}

// parseFilename pulls a filename from a Content-Disposition header (best-effort).
func parseFilename(cd string) string {
	const marker = "filename="
	idx := bytes.Index([]byte(cd), []byte(marker))
	if idx < 0 {
		return ""
	}
	rest := cd[idx+len(marker):]
	if len(rest) > 0 && rest[0] == '"' {
		end := bytes.IndexByte([]byte(rest[1:]), '"')
		if end < 0 {
			return rest[1:]
		}
		return rest[1 : 1+end]
	}
	end := bytes.IndexAny([]byte(rest), "; ")
	if end < 0 {
		return rest
	}
	return rest[:end]
}

// SyncOptions tunes the body of POST /v2/accounts/{id}/transactions/sync (and legacy).
type SyncOptions struct {
	// AccountID names the account for SyncLegacy, which needs it. Sync takes the
	// account as an argument.
	AccountID string
	Count     int
	// Cursor is the NextCursor of the page before. Without it, or with "now", the
	// API goes on from the position it stored for this API key and moves it, so
	// such a call is never sent twice.
	Cursor         string
	Options        SyncSubOptions
	IdempotencyKey string
}

// SyncSubOptions is the nested `options` block on a sync request.
type SyncSubOptions struct {
	// IncludeRunningBalance is not a parameter of the API: a setting of the
	// workspace decides. True returns a *tesote.ConfigError.
	//
	// Deprecated: leave it out.
	IncludeRunningBalance bool `json:"-"`
}

// Sync returns what was added, modified and removed in an account since a cursor.
// POST /v2/accounts/{id}/transactions/sync.
func (s *TransactionsService) Sync(ctx context.Context, accountID string, opts SyncOptions) (*tesote.TransactionSyncResponse, error) {
	if opts.AccountID != "" && opts.AccountID != accountID {
		return nil, &tesote.ConfigError{Field: "AccountID", Message: "differs from the account given as an argument"}
	}
	return s.sync(ctx, "POST /v2/accounts/{account_id}/transactions/sync", api.Params{}, opts, accountID)
}

// SyncLegacy is Sync over the older route, with the account in opts.AccountID.
// POST /v2/transactions/sync.
func (s *TransactionsService) SyncLegacy(ctx context.Context, opts SyncOptions) (*tesote.TransactionSyncResponse, error) {
	if opts.AccountID == "" {
		return nil, &tesote.ConfigError{Field: "AccountID", Message: "is required"}
	}
	return s.sync(ctx, "POST /v2/transactions/sync", api.Params{"tesote_account_id": opts.AccountID}, opts)
}

func (s *TransactionsService) sync(ctx context.Context, operation string, params api.Params, opts SyncOptions, ids ...string) (*tesote.TransactionSyncResponse, error) {
	if opts.Options.IncludeRunningBalance {
		return nil, &tesote.ConfigError{
			Field:   "IncludeRunningBalance",
			Message: "is not a parameter: a setting of the workspace decides",
		}
	}
	params.Number("count", opts.Count)
	params.Text("cursor", opts.Cursor)
	cursor := strings.TrimSpace(opts.Cursor)
	out := &tesote.TransactionSyncResponse{}
	_, err := api.Call(ctx, s.client, operation, api.Options{
		Params:         params,
		Out:            out,
		RetrySafe:      cursor != "" && cursor != "now",
		IdempotencyKey: opts.IdempotencyKey,
	}, ids...)
	if err != nil {
		return nil, err
	}
	return out, nil
}

// BulkOptions tunes POST /v2/transactions/bulk.
type BulkOptions struct {
	AccountIDs []string
	Page       int
	// PerPage is rows per account, up to 1000.
	PerPage   int
	StartDate string
	EndDate   string
	// Limit is another name for PerPage. Offset is sent as Page, so it must be a
	// multiple of Limit.
	Limit          int
	Offset         int
	IdempotencyKey string
}

// Bulk fetches one page of transactions for each of up to 100 accounts.
// POST /v2/transactions/bulk.
func (s *TransactionsService) Bulk(ctx context.Context, opts BulkOptions) (*tesote.BulkTransactionsResponse, error) {
	if len(opts.AccountIDs) == 0 {
		return nil, &tesote.ConfigError{Field: "AccountIDs", Message: "must not be empty"}
	}
	params := api.Params{"account_ids": opts.AccountIDs}
	params.Number("page", opts.Page)
	params.Number("per_page", opts.PerPage)
	params.Text("start_date", opts.StartDate)
	params.Text("end_date", opts.EndDate)
	if err := params.Page(opts.Limit, opts.Offset, bulkMaxPerPage); err != nil {
		return nil, err
	}
	out := &tesote.BulkTransactionsResponse{}
	_, err := api.Call(ctx, s.client, "POST /v2/transactions/bulk", api.Options{
		Params:         params,
		Out:            out,
		RetrySafe:      true, // why: it only reads; POST carries the list of accounts
		IdempotencyKey: opts.IdempotencyKey,
	})
	if err != nil {
		return nil, err
	}
	for i := range out.BulkResults {
		result := &out.BulkResults[i]
		result.Pagination.HasMore = len(result.Transactions) >= result.Pagination.PerPage
	}
	return out, nil
}

// SearchOptions tunes GET /v2/transactions/search.
type SearchOptions struct {
	Q         string
	AccountID string
	// Limit is another name for Filter.PerPage, up to 250. Offset is sent as the
	// page, so it must be a multiple of Limit.
	Limit  int
	Offset int
	Filter TransactionsFilter
}

// Search finds transactions across every account the API key can read. It needs
// Q, AccountID or a filter; a page, StartDate and EndDate alone are not enough.
// GET /v2/transactions/search.
func (s *TransactionsService) Search(ctx context.Context, opts SearchOptions) (*tesote.SearchTransactionsResponse, error) {
	if opts.Q != "" && opts.Filter.Q != "" && opts.Q != opts.Filter.Q {
		return nil, &tesote.ConfigError{Field: "Q", Message: "is given twice, with different values"}
	}
	params := opts.Filter.params()
	params.Text("q", opts.Q)
	params.Text("tesote_account_id", opts.AccountID)
	if !params.HasOtherThan("page", "per_page", "start_date", "end_date") {
		return nil, &tesote.ConfigError{
			Field:   "Q",
			Message: "give Q, AccountID or a filter; to the API a page, StartDate and EndDate are none",
		}
	}
	if err := params.Page(opts.Limit, opts.Offset, searchMaxPerPage); err != nil {
		return nil, err
	}
	out := &tesote.SearchTransactionsResponse{}
	_, err := api.Call(ctx, s.client, "GET /v2/transactions/search", api.Options{
		Params: params,
		Out:    out,
	})
	if err != nil {
		return nil, err
	}
	out.Total = out.Pagination.TotalCount
	return out, nil
}
