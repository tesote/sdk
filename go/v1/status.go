package v1

import (
	"context"

	tesote "github.com/tesote/sdk/go"
	"github.com/tesote/sdk/go/internal/api"
)

// StatusService groups v1 status endpoints.
type StatusService struct {
	client *tesote.Client
}

// Status returns API status. GET /status (unauthenticated).
func (s *StatusService) Status(ctx context.Context) (*tesote.StatusResponse, error) {
	out := &tesote.StatusResponse{}
	_, err := api.Call(ctx, s.client, "GET /status", api.Options{Expects: "status", Out: out})
	if err != nil {
		return nil, err
	}
	return out, nil
}

// Whoami returns the API key's identity. GET /whoami.
func (s *StatusService) Whoami(ctx context.Context) (*tesote.WhoamiResponse, error) {
	out := &tesote.WhoamiResponse{}
	_, err := api.Call(ctx, s.client, "GET /whoami", api.Options{Expects: "client", Out: out})
	if err != nil {
		return nil, err
	}
	return out, nil
}
