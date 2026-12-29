package v2

import (
	"context"

	tesote "github.com/tesote/sdk/go"
)

// BatchesService groups v2 batch endpoints.
//
// Deprecated: the API no longer has them. Every method returns a
// *tesote.EndpointRemovedError.
type BatchesService struct{}

// BatchOrderInput is one entry in the orders array of a batch create.
type BatchOrderInput struct {
	DestinationPaymentMethodID *string        `json:"destination_payment_method_id,omitempty"`
	Beneficiary                *Beneficiary   `json:"beneficiary,omitempty"`
	Amount                     string         `json:"amount"`
	Currency                   string         `json:"currency"`
	Description                string         `json:"description"`
	ScheduledFor               *string        `json:"scheduled_for,omitempty"`
	Metadata                   map[string]any `json:"metadata,omitempty"`
}

// BatchCreateOptions is the body for POST /v2/accounts/{id}/batches.
type BatchCreateOptions struct {
	Orders         []BatchOrderInput
	IdempotencyKey string
}

// Create returns a *tesote.EndpointRemovedError.
func (*BatchesService) Create(_ context.Context, _ string, _ BatchCreateOptions) (*tesote.BatchCreateResponse, error) {
	return nil, removed("Batches.Create")
}

// Show returns a *tesote.EndpointRemovedError.
func (*BatchesService) Show(_ context.Context, _, _ string) (*tesote.BatchSummary, error) {
	return nil, removed("Batches.Show")
}

// BatchActionOptions tunes idempotency for batch state transitions.
type BatchActionOptions struct {
	IdempotencyKey string
}

// Approve returns a *tesote.EndpointRemovedError.
func (*BatchesService) Approve(_ context.Context, _, _ string, _ BatchActionOptions) (*tesote.BatchApproveResponse, error) {
	return nil, removed("Batches.Approve")
}

// BatchSubmitOptions is the body for POST .../batches/{id}/submit.
type BatchSubmitOptions struct {
	Token          string
	IdempotencyKey string
}

// Submit returns a *tesote.EndpointRemovedError.
func (*BatchesService) Submit(_ context.Context, _, _ string, _ BatchSubmitOptions) (*tesote.BatchSubmitResponse, error) {
	return nil, removed("Batches.Submit")
}

// Cancel returns a *tesote.EndpointRemovedError.
func (*BatchesService) Cancel(_ context.Context, _, _ string, _ BatchActionOptions) (*tesote.BatchCancelResponse, error) {
	return nil, removed("Batches.Cancel")
}
