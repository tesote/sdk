package v2_test

import (
	"errors"
	"strings"
	"testing"
	"time"

	tesote "github.com/tesote/sdk/go"
	"github.com/tesote/sdk/go/v1"
	"github.com/tesote/sdk/go/v2"
)

// reads has every method that reads an answer with more than one part, and a whole answer for it.
func reads(c *tesote.Client) map[string]struct {
	answer string
	keys   []string
	call   func() error
} {
	old, now := v1.New(c), v2.New(c)
	type read = struct {
		answer string
		keys   []string
		call   func() error
	}
	list, accounts := []string{"transactions", "pagination"}, []string{"accounts", "pagination"}
	sync := []string{"added", "modified", "removed", "has_more"}
	return map[string]read{
		"v1 accounts": {`{"total":0,"accounts":[],"pagination":{}}`, accounts,
			func() error { _, err := old.Accounts.List(ctx, v1.AccountsListOptions{}); return err }},
		"v1 transactions": {`{"total":0,"transactions":[],"pagination":{}}`, list,
			func() error {
				_, err := old.Transactions.ListForAccount(ctx, "a1", v1.TransactionsListOptions{})
				return err
			}},
		"v2 accounts": {`{"total":0,"accounts":[],"pagination":{}}`, accounts,
			func() error { _, err := now.Accounts.List(ctx, v2.AccountsListOptions{}); return err }},
		"v2 transactions": {`{"total":0,"transactions":[],"pagination":{}}`, list,
			func() error {
				_, err := now.Transactions.ListForAccount(ctx, "a1", v2.TransactionsFilter{})
				return err
			}},
		"search": {`{"transactions":[],"pagination":{}}`, list,
			func() error { _, err := now.Transactions.Search(ctx, v2.SearchOptions{Q: "x"}); return err }},
		"bulk": {`{"results":[{"account_id":"a0","transactions":[],"pagination":{"per_page":50}},{"account_id":"a1","transactions":[],"pagination":{"per_page":50}}]}`,
			[]string{"results", "account_id", "transactions", "pagination", "per_page"},
			func() error {
				_, err := now.Transactions.Bulk(ctx, v2.BulkOptions{AccountIDs: []string{"a0", "a1"}})
				return err
			}},
		"sync": {`{"added":[],"modified":[],"removed":[],"next_cursor":null,"has_more":false}`, sync,
			func() error { _, err := now.Transactions.Sync(ctx, "a1", v2.SyncOptions{Cursor: "c0"}); return err }},
		"sync, older route": {`{"added":[],"modified":[],"removed":[],"next_cursor":null,"has_more":false}`, sync,
			func() error { _, err := now.Transactions.SyncLegacy(ctx, v2.SyncOptions{AccountID: "a1"}); return err }},
	}
}

func TestHalfAnAnswerIsAnError(t *testing.T) {
	for name := range reads(nil) {
		whole := reads(nil)[name]
		answers := []string{whole.answer}
		for _, key := range whole.keys {
			// why: the last one, so that in a bulk answer only the second account lacks it
			at := strings.LastIndex(whole.answer, `"`+key+`"`)
			answers = append(answers, whole.answer[:at]+`"other"`+whole.answer[at+len(key)+2:])
		}
		srv, _ := scriptedServer(t, answers...)
		call := reads(newClient(t, srv))[name].call
		if err := call(); err != nil {
			t.Errorf("%s: err = %v for a whole answer", name, err)
		}
		for _, key := range whole.keys {
			var apiErr *tesote.APIError
			if err := call(); !errors.As(err, &apiErr) || apiErr.ErrorCode != "DECODE_ERROR" {
				t.Errorf("%s without %s: err = %v, want DECODE_ERROR", name, key, err)
			}
		}
	}
}

func TestOnlyAWholeAnswerIsCached(t *testing.T) {
	srv, got := scriptedServer(t, `{}`, `{"accounts":[{"id":"a1"}],"pagination":{}}`)
	c := v2.New(newClient(t, srv, func(o *tesote.Options) { o.Cache = tesote.NewLRUCache(8) }))
	if _, err := c.Accounts.List(ctx, v2.AccountsListOptions{}); err == nil {
		t.Error("{}: expected an error")
	}
	for i := 0; i < 2; i++ {
		out, err := c.Accounts.List(ctx, v2.AccountsListOptions{})
		if err != nil || len(out.Accounts) != 1 {
			t.Errorf("read %d: %+v, %v", i+1, out, err)
		}
	}
	if len(*got) != 2 {
		t.Errorf("sent %d times, want 2", len(*got))
	}
}

func TestAnEntryThatIsNoWholeAnswerIsNotUsed(t *testing.T) {
	srv, got := scriptedServer(t, `{}`, `{"accounts":[],"pagination":{}}`)
	client := newClient(t, srv, func(o *tesote.Options) { o.Cache = tesote.NewLRUCache(8) })
	if _, err := client.Do(ctx, "GET", "/v2/accounts", tesote.RequestOptions{CacheTTL: time.Minute}); err != nil {
		t.Fatalf("Do: %v", err)
	}
	if _, err := v2.New(client).Accounts.List(ctx, v2.AccountsListOptions{}); err != nil || len(*got) != 2 {
		t.Errorf("sent %d times with err = %v, want 2", len(*got), err)
	}
}

func TestSearch_NeedsAFilter(t *testing.T) {
	c, got := scripted(t)
	for name, o := range map[string]v2.SearchOptions{
		"nothing":     {},
		"limit":       {Limit: 10},
		"page":        {Filter: v2.TransactionsFilter{Page: 2, PerPage: 10}},
		"date window": {Filter: v2.TransactionsFilter{StartDate: "2026-01-01", EndDate: "2026-01-31"}},
	} {
		if _, err := c.Transactions.Search(ctx, o); !errors.Is(err, tesote.ErrConfig) {
			t.Errorf("%s: err = %v, want ErrConfig", name, err)
		}
	}
	if len(*got) != 0 {
		t.Errorf("sent %d requests, want none", len(*got))
	}
	c, _ = scripted(t, searchAnswer, searchAnswer)
	for name, o := range map[string]v2.SearchOptions{
		"account": {AccountID: "a1"},
		"filter":  {Filter: v2.TransactionsFilter{TransactionDateAfter: "2026-01-01"}},
	} {
		if _, err := c.Transactions.Search(ctx, o); err != nil {
			t.Errorf("%s: %v", name, err)
		}
	}
}
