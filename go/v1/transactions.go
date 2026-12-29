package v1

import (
	"context"
	"time"

	tesote "github.com/tesote/sdk/go"
	"github.com/tesote/sdk/go/internal/api"
)

// TransactionsService groups v1 transaction endpoints.
type TransactionsService struct {
	client *tesote.Client
}

// TransactionsListOptions tunes GET /v1/accounts/{id}/transactions.
type TransactionsListOptions struct {
	StartDate            string
	EndDate              string
	Scope                string
	Page                 int
	PerPage              int
	TransactionsAfterID  string
	TransactionsBeforeID string
}

func (o TransactionsListOptions) params() api.Params {
	p := api.Params{}
	p.Text("start_date", o.StartDate)
	p.Text("end_date", o.EndDate)
	p.Text("scope", o.Scope)
	p.Number("page", o.Page)
	p.Number("per_page", o.PerPage)
	p.Text("transactions_after_id", o.TransactionsAfterID)
	p.Text("transactions_before_id", o.TransactionsBeforeID)
	return p
}

// ListForAccount lists transactions for an account. GET /v1/accounts/{id}/transactions.
func (s *TransactionsService) ListForAccount(ctx context.Context, accountID string, opts TransactionsListOptions) (*tesote.TransactionListResponse, error) {
	out := &tesote.TransactionListResponse{}
	_, err := api.Call(ctx, s.client, "GET /v1/accounts/{account_id}/transactions", api.Options{
		Params:  opts.params(),
		Expects: "transactions",
		Out:     out,
	}, accountID)
	if err != nil {
		return nil, err
	}
	return out, nil
}

// Get fetches a single transaction. GET /v1/transactions/{id}.
func (s *TransactionsService) Get(ctx context.Context, id string) (*tesote.Transaction, error) {
	var out struct {
		Transaction *tesote.Transaction `json:"transaction"`
	}
	_, err := api.Call(ctx, s.client, "GET /v1/transactions/{transaction_id}", api.Options{
		Expects:  "transaction",
		Out:      &out,
		CacheTTL: 5 * time.Minute,
	}, id)
	if err != nil {
		return nil, err
	}
	return out.Transaction, nil
}
