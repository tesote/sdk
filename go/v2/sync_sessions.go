package v2

import (
	"context"

	tesote "github.com/tesote/sdk/go"
	"github.com/tesote/sdk/go/internal/api"
)

// Sessions per page: the default, and the most the API gives also when asked for
// more.
const (
	defaultSessionsLimit = 50
	maxSessionsLimit     = 100
)

// SyncSessionsService groups v2 sync-session endpoints.
type SyncSessionsService struct {
	client *tesote.Client
}

// SyncSessionsListOptions tunes GET /v2/accounts/{id}/sync_sessions.
type SyncSessionsListOptions struct {
	Limit  int
	Offset int
	Status string
}

func (o SyncSessionsListOptions) params() api.Params {
	p := api.Params{}
	p.Number("limit", o.Limit)
	p.Number("offset", o.Offset)
	p.Text("status", o.Status)
	return p
}

// List lists sync sessions for an account.
// GET /v2/accounts/{id}/sync_sessions.
func (s *SyncSessionsService) List(ctx context.Context, accountID string, opts SyncSessionsListOptions) (*tesote.SyncSessionListResponse, error) {
	out := &tesote.SyncSessionListResponse{}
	_, err := api.Call(ctx, s.client, "GET /v2/accounts/{account_id}/sync_sessions", api.Options{
		Params:  opts.params(),
		Expects: "sessions",
		Out:     out,
	}, accountID)
	if err != nil {
		return nil, err
	}
	out.Offset = opts.Offset
	out.Limit = opts.Limit
	if out.Limit == 0 {
		out.Limit = defaultSessionsLimit
	}
	if out.Limit > maxSessionsLimit {
		out.Limit = maxSessionsLimit
	}
	out.HasMore = len(out.SyncSessions) >= out.Limit
	return out, nil
}

// Get fetches a single sync session.
// GET /v2/accounts/{id}/sync_sessions/{session_id}.
func (s *SyncSessionsService) Get(ctx context.Context, accountID, sessionID string) (*tesote.SyncSession, error) {
	out := &tesote.SyncSession{}
	_, err := api.Call(ctx, s.client, "GET /v2/accounts/{account_id}/sync_sessions/{session_id}", api.Options{
		Expects: "id",
		Out:     out,
	}, accountID, sessionID)
	if err != nil {
		return nil, err
	}
	return out, nil
}
