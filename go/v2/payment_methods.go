package v2

import (
	"context"

	tesote "github.com/tesote/sdk/go"
)

// PaymentMethodsService groups v2 payment-method endpoints.
//
// Deprecated: the API no longer has them. Every method returns a
// *tesote.EndpointRemovedError.
type PaymentMethodsService struct{}

// PaymentMethodsListOptions tunes GET /v2/payment_methods.
type PaymentMethodsListOptions struct {
	Limit          int
	Offset         int
	MethodType     string
	Currency       string
	CounterpartyID string
	Verified       *bool
}

// List returns a *tesote.EndpointRemovedError.
func (*PaymentMethodsService) List(_ context.Context, _ PaymentMethodsListOptions) (*tesote.PaymentMethodListResponse, error) {
	return nil, removed("PaymentMethods.List")
}

// Get returns a *tesote.EndpointRemovedError.
func (*PaymentMethodsService) Get(_ context.Context, _ string) (*tesote.PaymentMethod, error) {
	return nil, removed("PaymentMethods.Get")
}

// PaymentMethodCounterpartyInput is the inline counterparty block on create.
type PaymentMethodCounterpartyInput struct {
	Name string `json:"name"`
}

// PaymentMethodInput is the body wrapped under "payment_method" for create/update.
type PaymentMethodInput struct {
	MethodType     string                          `json:"method_type,omitempty"`
	Currency       string                          `json:"currency,omitempty"`
	Label          *string                         `json:"label,omitempty"`
	CounterpartyID *string                         `json:"counterparty_id,omitempty"`
	Counterparty   *PaymentMethodCounterpartyInput `json:"counterparty,omitempty"`
	Details        map[string]any                  `json:"details,omitempty"`
}

// PaymentMethodMutateOptions wraps the body with idempotency control.
type PaymentMethodMutateOptions struct {
	Input          PaymentMethodInput
	IdempotencyKey string
}

// Create returns a *tesote.EndpointRemovedError.
func (*PaymentMethodsService) Create(_ context.Context, _ PaymentMethodMutateOptions) (*tesote.PaymentMethod, error) {
	return nil, removed("PaymentMethods.Create")
}

// Update returns a *tesote.EndpointRemovedError.
func (*PaymentMethodsService) Update(_ context.Context, _ string, _ PaymentMethodMutateOptions) (*tesote.PaymentMethod, error) {
	return nil, removed("PaymentMethods.Update")
}

// PaymentMethodDeleteOptions tunes idempotency for Delete.
type PaymentMethodDeleteOptions struct {
	IdempotencyKey string
}

// Delete returns a *tesote.EndpointRemovedError.
func (*PaymentMethodsService) Delete(_ context.Context, _ string, _ PaymentMethodDeleteOptions) error {
	return removed("PaymentMethods.Delete")
}
