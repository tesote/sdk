package v2

import (
	"context"

	tesote "github.com/tesote/sdk/go"
)

// TransactionOrdersService groups v2 transaction-order endpoints.
//
// Deprecated: the API no longer has them. Every method returns a
// *tesote.EndpointRemovedError.
type TransactionOrdersService struct{}

// TransactionOrdersListOptions tunes GET /v2/accounts/{id}/transaction_orders.
type TransactionOrdersListOptions struct {
	Limit         int
	Offset        int
	Status        string
	CreatedAfter  string
	CreatedBefore string
	BatchID       string
}

// List returns a *tesote.EndpointRemovedError.
func (*TransactionOrdersService) List(_ context.Context, _ string, _ TransactionOrdersListOptions) (*tesote.TransactionOrderListResponse, error) {
	return nil, removed("TransactionOrders.List")
}

// Get returns a *tesote.EndpointRemovedError.
func (*TransactionOrdersService) Get(_ context.Context, _, _ string) (*tesote.TransactionOrder, error) {
	return nil, removed("TransactionOrders.Get")
}

// Beneficiary is the on-the-fly beneficiary block accepted by Create.
type Beneficiary struct {
	Name                 string  `json:"name"`
	BankCode             *string `json:"bank_code,omitempty"`
	AccountNumber        *string `json:"account_number,omitempty"`
	IdentificationType   *string `json:"identification_type,omitempty"`
	IdentificationNumber *string `json:"identification_number,omitempty"`
}

// TransactionOrderCreateOptions is the body for POST .../transaction_orders.
type TransactionOrderCreateOptions struct {
	DestinationPaymentMethodID *string        `json:"destination_payment_method_id,omitempty"`
	Beneficiary                *Beneficiary   `json:"beneficiary,omitempty"`
	Amount                     string         `json:"amount"`
	Currency                   string         `json:"currency"`
	Description                string         `json:"description"`
	ScheduledFor               *string        `json:"scheduled_for,omitempty"`
	IdempotencyKey             *string        `json:"idempotency_key,omitempty"`
	Metadata                   map[string]any `json:"metadata,omitempty"`
}

// Create returns a *tesote.EndpointRemovedError.
func (*TransactionOrdersService) Create(_ context.Context, _ string, _ TransactionOrderCreateOptions) (*tesote.TransactionOrder, error) {
	return nil, removed("TransactionOrders.Create")
}

// SubmitOrderOptions is the body for POST .../transaction_orders/{id}/submit.
type SubmitOrderOptions struct {
	Token          string
	IdempotencyKey string
}

// Submit returns a *tesote.EndpointRemovedError.
func (*TransactionOrdersService) Submit(_ context.Context, _, _ string, _ SubmitOrderOptions) (*tesote.TransactionOrder, error) {
	return nil, removed("TransactionOrders.Submit")
}

// CancelOrderOptions wraps idempotency tuning for Cancel.
type CancelOrderOptions struct {
	IdempotencyKey string
}

// Cancel returns a *tesote.EndpointRemovedError.
func (*TransactionOrdersService) Cancel(_ context.Context, _, _ string, _ CancelOrderOptions) (*tesote.TransactionOrder, error) {
	return nil, removed("TransactionOrders.Cancel")
}
