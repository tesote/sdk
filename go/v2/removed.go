package v2

import tesote "github.com/tesote/sdk/go"

// removed is the error of a method whose endpoint the API has taken away.
// Nothing was sent.
func removed(method string) error {
	return &tesote.EndpointRemovedError{Method: method}
}
