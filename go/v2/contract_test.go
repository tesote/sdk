package v2_test

import (
	"context"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"reflect"
	"testing"

	tesote "github.com/tesote/sdk/go"
	"github.com/tesote/sdk/go/v1"
	"github.com/tesote/sdk/go/v2"
)

// Request and answer shapes of the API, as spec/v1.openapi.yaml and spec/v2.openapi.yaml have them.

const (
	searchAnswer = `{"transactions":[{"id":"t1","data":{"description_2":"branch 7"},` +
		`"counterparty":{"name":"Acme","external_identifier":"c-1","email":"a@example.test"}}],` +
		`"pagination":{"page":3,"per_page":25,"total_pages":9,"total_count":10000,"total_capped":true}}`
	bulkAnswer = `{"results":[{"account_id":"a1","total":2,"transactions":[{"id":"t1"},{"id":"t2"}],` +
		`"pagination":{"current_page":1,"per_page":2,"total_pages":6,"total_count":12}}]}`
	syncAnswer = `{"added":[{"transaction_id":"t1","description_2":"branch 7",` +
		`"intercompany_transfer":{"id":"i1","status":"paired","direction":"outgoing"}}],"modified":[],"removed":[],` +
		`"next_cursor":"c1","has_more":false,"cursor_used":"c0","cursor_resolved_from":"explicit"}`
	sessionsAnswer = `{"total":2,"sessions":[{"id":"s1"},{"id":"s2","performance":` +
		`{"total_duration":90,"complexity_score":"1.5","sync_speed_score":null}}]}`
)

var ctx = context.Background()

func wantQuery(t *testing.T, got url.Values, want map[string]string) {
	t.Helper()
	flat := map[string]string{}
	for k := range got {
		flat[k] = got.Get(k)
	}
	if !reflect.DeepEqual(flat, want) {
		t.Errorf("query = %v, want %v", flat, want)
	}
}

func TestSearch_SendsTheNamesTheAPIReads(t *testing.T) {
	c, got := scripted(t, searchAnswer)
	out, err := c.Transactions.Search(ctx, v2.SearchOptions{Q: "coffee", AccountID: "a1", Limit: 25, Offset: 50})
	if err != nil {
		t.Fatalf("Search: %v", err)
	}
	wantQuery(t, (*got)[0].query, map[string]string{"q": "coffee", "tesote_account_id": "a1", "per_page": "25", "page": "3"})
	if out.Total != 10000 {
		t.Errorf("total = %d, want 10000", out.Total)
	}
}

func TestSearch_NeedsNoQWithAnotherFilter(t *testing.T) {
	c, got := scripted(t, searchAnswer)
	filter := v2.TransactionsFilter{ReferenceCode: "R1", Page: 2}
	if _, err := c.Transactions.Search(ctx, v2.SearchOptions{Filter: filter}); err != nil {
		t.Fatalf("Search: %v", err)
	}
	wantQuery(t, (*got)[0].query, map[string]string{"reference_code": "R1", "page": "2"})
}

func TestRefusesWhatTheAPIWouldIgnore(t *testing.T) {
	c, got := scripted(t)
	search := func(o v2.SearchOptions) error {
		o.Q = "x"
		_, err := c.Transactions.Search(ctx, o)
		return err
	}
	export := func(f v2.TransactionsFilter) error {
		_, err := c.Transactions.Export(ctx, "a1", v2.ExportOptions{Filter: f})
		return err
	}
	for name, err := range map[string]error{
		"search: offset between pages": search(v2.SearchOptions{Limit: 20, Offset: 30}),
		"search: limit over the page":  search(v2.SearchOptions{Limit: 251}),
		"search: both pairs":           search(v2.SearchOptions{Limit: 20, Filter: v2.TransactionsFilter{Page: 2}}),
		"search: cursor":               search(v2.SearchOptions{Filter: v2.TransactionsFilter{TransactionsAfterID: "t1"}}),
		"search: scope":                search(v2.SearchOptions{Filter: v2.TransactionsFilter{Scope: "all"}}),
		"export: page":                 export(v2.TransactionsFilter{Page: 2}),
		"export: per_page":             export(v2.TransactionsFilter{PerPage: 2}),
		"export: scope":                export(v2.TransactionsFilter{Scope: "all"}),
		"export: cursor":               export(v2.TransactionsFilter{TransactionsBeforeID: "t1"}),
		"sync: running balance": func() error {
			o := v2.SyncOptions{Options: v2.SyncSubOptions{IncludeRunningBalance: true}}
			_, err := c.Transactions.Sync(ctx, "a1", o)
			return err
		}(),
		"legacy sync: no account": func() error {
			_, err := c.Transactions.SyncLegacy(ctx, v2.SyncOptions{Count: 10})
			return err
		}(),
		"empty id": func() error { _, err := c.Accounts.Get(ctx, ""); return err }(),
	} {
		if !errors.Is(err, tesote.ErrConfig) {
			t.Errorf("%s: err = %v, want ErrConfig", name, err)
		}
	}
	if len(*got) != 0 {
		t.Errorf("sent %d requests, want none", len(*got))
	}
}

func TestBulk_ReadsResultsAndSendsAPage(t *testing.T) {
	c, got := scripted(t, "503 {}", bulkAnswer)
	out, err := c.Transactions.Bulk(ctx, v2.BulkOptions{AccountIDs: []string{"a1"}, Limit: 2, Offset: 2})
	if err != nil {
		t.Fatalf("Bulk: %v", err)
	}
	if len(*got) != 2 {
		t.Errorf("sent %d times, want 2: it only reads", len(*got))
	}
	want := map[string]any{"account_ids": []any{"a1"}, "page": 2.0, "per_page": 2.0}
	if !reflect.DeepEqual((*got)[0].body, want) {
		t.Errorf("body = %v, want %v", (*got)[0].body, want)
	}
	if len(out.BulkResults) != 1 || len(out.BulkResults[0].Transactions) != 2 {
		t.Fatalf("results = %+v", out.BulkResults)
	}
	if page := out.BulkResults[0].Pagination; !page.HasMore || page.PerPage != 2 {
		t.Errorf("pagination = %+v, want a full page of 2", page)
	}
}

func TestSync_IsSentAgainOnlyWithItsOwnCursor(t *testing.T) {
	for cursor, want := range map[string]int{"": 1, "now": 1, "c0": 2} {
		c, got := scripted(t, "503 {}", syncAnswer)
		_, err := c.Transactions.Sync(ctx, "a1", v2.SyncOptions{Cursor: cursor})
		if (err == nil) != (want == 2) || len(*got) != want {
			t.Errorf("cursor %q: sent %d times with err = %v, want %d", cursor, len(*got), err, want)
		}
	}
}

func TestAccountSync_IsSentOnce(t *testing.T) {
	c, got := scripted(t, "503 {}", `{}`)
	if _, err := c.Accounts.Sync(ctx, "a1", v2.AccountSyncOptions{}); !errors.Is(err, tesote.ErrServiceUnavailable) {
		t.Errorf("err = %v, want ErrServiceUnavailable", err)
	}
	if len(*got) != 1 {
		t.Errorf("sent %d times, want 1", len(*got))
	}
}

func TestSingleRecordsAreReadFromTheirEnvelope(t *testing.T) {
	account, transaction := `{"account":{"id":"a1","name":"Main"}}`, `{"transaction":{"id":"t1"}}`
	c, got := scripted(t, account, transaction)
	a, err := c.Accounts.Get(ctx, "a/1")
	if err != nil || a.Name != "Main" {
		t.Errorf("v2 account = %+v, %v", a, err)
	}
	if path := (*got)[0].path; path != "/v2/accounts/a%2F1" {
		t.Errorf("path = %q: the id is not escaped", path)
	}
	if tx, err := c.Transactions.Get(ctx, "t1"); err != nil || tx.ID != "t1" {
		t.Errorf("v2 transaction = %+v, %v", tx, err)
	}

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/v1/accounts/a1" {
			_, _ = io.WriteString(w, account)
			return
		}
		_, _ = io.WriteString(w, transaction)
	}))
	defer srv.Close()
	old := v1.New(newClient(t, srv))
	if a, err := old.Accounts.Get(ctx, "a1"); err != nil || a.Name != "Main" {
		t.Errorf("v1 account = %+v, %v", a, err)
	}
	if tx, err := old.Transactions.Get(ctx, "t1"); err != nil || tx.ID != "t1" {
		t.Errorf("v1 transaction = %+v, %v", tx, err)
	}
}

func TestAnAnswerWithoutItsKeyIsAnError(t *testing.T) {
	odd := `{"id":"a1","something":[]}`
	c, _ := scripted(t, odd, odd, odd, odd, odd, odd)
	calls := map[string]func() error{
		"bulk": func() error {
			_, err := c.Transactions.Bulk(ctx, v2.BulkOptions{AccountIDs: []string{"a1"}})
			return err
		},
		"transaction":  func() error { _, err := c.Transactions.Get(ctx, "t1"); return err },
		"transactions": func() error { _, err := c.Transactions.ListForAccount(ctx, "a1", v2.TransactionsFilter{}); return err },
		"account":      func() error { _, err := c.Accounts.Get(ctx, "a1"); return err },
		"accounts":     func() error { _, err := c.Accounts.List(ctx, v2.AccountsListOptions{}); return err },
		"sessions":     func() error { _, err := c.SyncSessions.List(ctx, "a1", v2.SyncSessionsListOptions{}); return err },
	}
	for name, call := range calls {
		var apiErr *tesote.APIError
		if err := call(); !errors.As(err, &apiErr) || apiErr.ErrorCode != "DECODE_ERROR" {
			t.Errorf("%s: err = %v, want DECODE_ERROR", name, err)
		}
	}
}

func TestSyncSessions_ListReadsSessions(t *testing.T) {
	c, _ := scripted(t, sessionsAnswer)
	out, err := c.SyncSessions.List(ctx, "a1", v2.SyncSessionsListOptions{Limit: 2, Offset: 4})
	if err != nil {
		t.Fatalf("List: %v", err)
	}
	if len(out.SyncSessions) != 2 || out.Limit != 2 || out.Offset != 4 || !out.HasMore {
		t.Errorf("page = %+v", out)
	}
}

func TestRemovedEndpointsReturnAnErrorWithoutARequest(t *testing.T) {
	c, got := scripted(t)
	for name, call := range map[string]func() error{
		"orders list": func() error {
			_, err := c.TransactionOrders.List(ctx, "a1", v2.TransactionOrdersListOptions{})
			return err
		},
		"orders get": func() error { _, err := c.TransactionOrders.Get(ctx, "a1", "o1"); return err },
		"orders create": func() error {
			_, err := c.TransactionOrders.Create(ctx, "a1", v2.TransactionOrderCreateOptions{})
			return err
		},
		"orders submit": func() error {
			_, err := c.TransactionOrders.Submit(ctx, "a1", "o1", v2.SubmitOrderOptions{})
			return err
		},
		"orders cancel": func() error {
			_, err := c.TransactionOrders.Cancel(ctx, "a1", "o1", v2.CancelOrderOptions{})
			return err
		},
		"batches create":  func() error { _, err := c.Batches.Create(ctx, "a1", v2.BatchCreateOptions{}); return err },
		"batches show":    func() error { _, err := c.Batches.Show(ctx, "a1", "b1"); return err },
		"batches approve": func() error { _, err := c.Batches.Approve(ctx, "a1", "b1", v2.BatchActionOptions{}); return err },
		"batches submit":  func() error { _, err := c.Batches.Submit(ctx, "a1", "b1", v2.BatchSubmitOptions{}); return err },
		"batches cancel":  func() error { _, err := c.Batches.Cancel(ctx, "a1", "b1", v2.BatchActionOptions{}); return err },
		"methods list":    func() error { _, err := c.PaymentMethods.List(ctx, v2.PaymentMethodsListOptions{}); return err },
		"methods get":     func() error { _, err := c.PaymentMethods.Get(ctx, "p1"); return err },
		"methods create":  func() error { _, err := c.PaymentMethods.Create(ctx, v2.PaymentMethodMutateOptions{}); return err },
		"methods update": func() error {
			_, err := c.PaymentMethods.Update(ctx, "p1", v2.PaymentMethodMutateOptions{})
			return err
		},
		"methods delete": func() error { return c.PaymentMethods.Delete(ctx, "p1", v2.PaymentMethodDeleteOptions{}) },
	} {
		if err := call(); !errors.Is(err, tesote.ErrEndpointRemoved) {
			t.Errorf("%s: err = %v, want ErrEndpointRemoved", name, err)
		}
	}
	if len(*got) != 0 {
		t.Errorf("sent %d requests, want none", len(*got))
	}
}
