package v2_test

import (
	"reflect"
	"regexp"
	"sort"
	"strings"
	"testing"

	"github.com/tesote/sdk/go/internal/api"
	"github.com/tesote/sdk/go/v1"
	"github.com/tesote/sdk/go/v2"
)

// anyAnswer has every key that a list, a sync, a search or a bulk read must have.
const anyAnswer = `{"accounts":[],"transactions":[],"pagination":{"has_more":false,"total_count":0,"total_pages":0},"sessions":[],"results":[],` +
	`"sync_session_id":"s1","added":[],"modified":[],"removed":[],"has_more":false}`

var words = regexp.MustCompile(`([a-z0-9])([A-Z])`)

// filled sets every field of the options except those named in without: a text to its own
// name on the wire, a number to 1. A field that is added later is set too.
func filled[T any](without ...string) T {
	var options T
	fill(reflect.ValueOf(&options).Elem(), " "+strings.Join(without, " ")+" ")
	return options
}

func fill(options reflect.Value, without string) {
	for i := 0; i < options.NumField(); i++ {
		name, field := options.Type().Field(i).Name, options.Field(i)
		if strings.Contains(without, " "+name+" ") {
			continue
		}
		switch field.Kind() {
		case reflect.Struct:
			fill(field, without)
		case reflect.Int:
			field.SetInt(1)
		case reflect.Bool:
			field.SetBool(true)
		case reflect.String:
			field.SetString(strings.ToLower(words.ReplaceAllString(name, "${1}_$2")))
		case reflect.Slice:
			field.Set(reflect.ValueOf([]string{"a1"}))
		default:
			panic("no value for " + name)
		}
	}
}

// Every option of every method, against the parameter names of the operation: one that does not
// reach the wire fails, and so does a name in the table that no option sends.
func TestEveryOptionIsSentUnderItsName(t *testing.T) {
	srv, got := scriptedServer(t, strings.Split(strings.Repeat(anyAnswer+"\n", 11), "\n")...)
	c := newClient(t, srv)
	old, now := v1.New(c), v2.New(c)
	calls := map[string]func() error{
		"GET /v1/accounts": func() error { _, err := old.Accounts.List(ctx, filled[v1.AccountsListOptions]()); return err },
		"GET /v1/accounts/{account_id}/transactions": func() error {
			_, err := old.Transactions.ListForAccount(ctx, "a1", filled[v1.TransactionsListOptions]())
			return err
		},
		"GET /v2/accounts": func() error { _, err := now.Accounts.List(ctx, filled[v2.AccountsListOptions]()); return err },
		"POST /v2/accounts/{account_id}/sync": func() error {
			_, err := now.Accounts.Sync(ctx, "a1", filled[v2.AccountSyncOptions]())
			return err
		},
		"GET /v2/accounts/{account_id}/transactions": func() error {
			_, err := now.Transactions.ListForAccount(ctx, "a1", filled[v2.TransactionsFilter]())
			return err
		},
		"GET /v2/accounts/{account_id}/transactions/export": func() error {
			_, err := now.Transactions.Export(ctx, "a1", filled[v2.ExportOptions](
				"Scope", "Page", "PerPage", "TransactionsAfterID", "TransactionsBeforeID"))
			return err
		},
		"POST /v2/accounts/{account_id}/transactions/sync": func() error {
			_, err := now.Transactions.Sync(ctx, "account_id", filled[v2.SyncOptions]("IncludeRunningBalance"))
			return err
		},
		"GET /v2/accounts/{account_id}/sync_sessions": func() error {
			_, err := now.SyncSessions.List(ctx, "a1", filled[v2.SyncSessionsListOptions]())
			return err
		},
		"POST /v2/transactions/sync": func() error {
			_, err := now.Transactions.SyncLegacy(ctx, filled[v2.SyncOptions]("IncludeRunningBalance"))
			return err
		},
		"POST /v2/transactions/bulk": func() error {
			_, err := now.Transactions.Bulk(ctx, filled[v2.BulkOptions]("Limit", "Offset"))
			return err
		},
		"GET /v2/transactions/search": func() error {
			_, err := now.Transactions.Search(ctx, filled[v2.SearchOptions](
				"Limit", "Offset", "Scope", "TransactionsAfterID", "TransactionsBeforeID"))
			return err
		},
	}
	for operation, want := range api.Operations {
		call := calls[operation]
		if call == nil {
			if len(want) > 0 {
				t.Errorf("%s: has parameters and no case here", operation)
			}
			continue
		}
		if err := call(); err != nil {
			t.Errorf("%s: %v", operation, err)
			continue
		}
		request := (*got)[len(*got)-1]
		wire := request.body
		if request.method == "GET" {
			wire = map[string]any{}
			for name := range request.query {
				wire[name] = request.query.Get(name)
			}
		} else if key := request.header.Get("Idempotency-Key"); key != "idempotency_key" {
			t.Errorf("%s: Idempotency-Key = %q", operation, key)
		}
		var names []string
		for name, value := range wire {
			names = append(names, name)
			text, ok := value.(string)
			if ok && text != "1" && text != "true" && text != strings.TrimPrefix(name, "tesote_") {
				t.Errorf("%s: %s has the value of %s", operation, name, text)
			}
		}
		want = append([]string{}, want...)
		sort.Strings(names)
		sort.Strings(want)
		if strings.Join(names, " ") != strings.Join(want, " ") {
			t.Errorf("%s: sent %v, want %v", operation, names, want)
		}
	}
}
