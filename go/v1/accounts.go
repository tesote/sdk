package v1

import (
	"context"
	"time"

	tesote "github.com/tesote/sdk/go"
	"github.com/tesote/sdk/go/internal/api"
)

// AccountsService groups v1 account endpoints.
type AccountsService struct {
	client *tesote.Client
}

// AccountsListOptions tunes GET /v1/accounts.
type AccountsListOptions struct {
	Page    int
	PerPage int
	Include string
	Sort    string
}

func (o AccountsListOptions) params() api.Params {
	p := api.Params{}
	p.Number("page", o.Page)
	p.Number("per_page", o.PerPage)
	p.Text("include", o.Include)
	p.Text("sort", o.Sort)
	return p
}

// List lists accounts. GET /v1/accounts.
func (s *AccountsService) List(ctx context.Context, opts AccountsListOptions) (*tesote.AccountListResponse, error) {
	out := &tesote.AccountListResponse{}
	_, err := api.Call(ctx, s.client, "GET /v1/accounts", api.Options{
		Params:   opts.params(),
		Expects:  "accounts",
		Out:      out,
		CacheTTL: time.Minute,
	})
	if err != nil {
		return nil, err
	}
	return out, nil
}

// Get fetches a single account. GET /v1/accounts/{id}.
func (s *AccountsService) Get(ctx context.Context, id string) (*tesote.Account, error) {
	var out struct {
		Account *tesote.Account `json:"account"`
	}
	_, err := api.Call(ctx, s.client, "GET /v1/accounts/{account_id}", api.Options{
		Expects:  "account",
		Out:      &out,
		CacheTTL: 5 * time.Minute,
	}, id)
	if err != nil {
		return nil, err
	}
	return out.Account, nil
}
