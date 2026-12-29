package tesote

import (
	"encoding/json"
	"errors"
	"net/http"
	"testing"
)

// What version 0.2.0 took, the SDK still takes.

func TestModels_ReadTheNamesOfEarlierVersions(t *testing.T) {
	var bulk BulkTransactionsResponse
	if err := json.Unmarshal([]byte(`{"bulk_results":[{"account_id":"a1"}]}`), &bulk); err != nil || len(bulk.BulkResults) != 1 {
		t.Errorf("bulk = %+v, %v", bulk, err)
	}
	var page SyncSessionListResponse
	old := `{"sync_sessions":[{"id":"s1"}],"limit":1,"offset":3,"has_more":true}`
	if err := json.Unmarshal([]byte(old), &page); err != nil || len(page.SyncSessions) != 1 || page.Offset != 3 || !page.HasMore {
		t.Errorf("page = %+v, %v", page, err)
	}
	var found SearchTransactionsResponse
	if err := json.Unmarshal([]byte(`{"transactions":[],"total":4}`), &found); err != nil || found.Total != 4 {
		t.Errorf("found = %+v, %v", found, err)
	}
	if text, err := json.Marshal(BulkTransactionsResponse{}); err != nil || string(text) != `{"results":null}` {
		t.Errorf("written as %s, %v", text, err)
	}
}

// Both codes had the type of their status before they had one of their own.
func TestErrors_AreStillFoundByTheTypeOfTheirStatus(t *testing.T) {
	slow := MapAPIError(&http.Response{StatusCode: 503}, []byte(`{"error_code":"QUERY_TIMEOUT"}`), RequestSummary{})
	var unavailable *ServiceUnavailableError
	if !errors.As(slow, &unavailable) || !errors.Is(slow, ErrServiceUnavailable) || !errors.Is(slow, ErrQueryTimeout) {
		t.Errorf("QUERY_TIMEOUT: %#v", slow)
	}
	fixed := MapAPIError(&http.Response{StatusCode: 422}, []byte(`{"error_code":"ACCOUNT_NOT_SYNCABLE"}`), RequestSummary{})
	var unprocessable *UnprocessableContentError
	if !errors.As(fixed, &unprocessable) || !errors.Is(fixed, ErrUnprocessableContent) || !errors.Is(fixed, ErrAccountNotSyncable) {
		t.Errorf("ACCOUNT_NOT_SYNCABLE: %#v", fixed)
	}
	for _, err := range []error{slow, fixed} {
		var apiErr *APIError
		if !errors.As(err, &apiErr) || apiErr.HTTPStatus == 0 {
			t.Errorf("%T: no *APIError", err)
		}
	}
}
