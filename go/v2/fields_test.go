package v2_test

import (
	"testing"

	"github.com/tesote/sdk/go/v2"
)

func TestSearch_KeepsThePaginationAndEveryField(t *testing.T) {
	c, got := scripted(t, searchAnswer)
	filter := v2.TransactionsFilter{ExternalServiceID: "R1"}
	out, err := c.Transactions.Search(ctx, v2.SearchOptions{Filter: filter})
	if err != nil {
		t.Fatalf("Search: %v", err)
	}
	wantQuery(t, (*got)[0].query, map[string]string{"external_service_id": "R1"})
	if p := out.Pagination; p.Page != 3 || p.PerPage != 25 || p.TotalPages != 9 || !p.TotalCapped {
		t.Errorf("pagination = %+v", p)
	}
	tx := out.Transactions[0]
	if tx.Data.Description2 == nil || *tx.Data.Description2 != "branch 7" {
		t.Errorf("description_2 = %v", tx.Data.Description2)
	}
	if *tx.Counterparty.ExternalIdentifier != "c-1" || *tx.Counterparty.Email != "a@example.test" {
		t.Errorf("counterparty = %+v", tx.Counterparty)
	}
}

func TestList_KeepsTheCappedFlag(t *testing.T) {
	c, _ := scripted(t, `{"total":10000,"total_capped":true,"transactions":[],"pagination":{"has_more":false,"total_count":0,"total_pages":0}}`)
	out, err := c.Transactions.ListForAccount(ctx, "a1", v2.TransactionsFilter{})
	if err != nil || !out.TotalCapped {
		t.Errorf("list = %+v, %v", out, err)
	}
}

func TestBulk_TakesDatesAndKeepsTheNumbers(t *testing.T) {
	c, got := scripted(t, bulkAnswer)
	out, err := c.Transactions.Bulk(ctx, v2.BulkOptions{AccountIDs: []string{"a1"}, StartDate: "2026-01-01"})
	if err != nil {
		t.Fatalf("Bulk: %v", err)
	}
	if (*got)[0].body["start_date"] != "2026-01-01" {
		t.Errorf("body = %v", (*got)[0].body)
	}
	result := out.BulkResults[0]
	if p := result.Pagination; result.Total != 2 || p.CurrentPage != 1 || p.TotalPages != 6 || p.TotalCount != 12 {
		t.Errorf("result = %+v", result)
	}
}

func TestSyncLegacy_SendsTheAccount(t *testing.T) {
	c, got := scripted(t, syncAnswer)
	out, err := c.Transactions.SyncLegacy(ctx, v2.SyncOptions{AccountID: "a1", Cursor: "c0"})
	if err != nil {
		t.Fatalf("SyncLegacy: %v", err)
	}
	if body := (*got)[0].body; body["tesote_account_id"] != "a1" || body["cursor"] != "c0" || len(body) != 2 {
		t.Errorf("body = %v", body)
	}
	if *out.CursorUsed != "c0" || out.CursorResolvedFrom != "explicit" {
		t.Errorf("sync = %+v", out)
	}
	if added := out.Added[0]; *added.Description2 != "branch 7" || added.IntercompanyTransfer.Direction != "outgoing" {
		t.Errorf("added = %+v", added)
	}
}

func TestAccountSync_KeepsTheBalanceSync(t *testing.T) {
	c, _ := scripted(t, `202 {"sync_session_id":"s1","balance_sync":{"status":"started"}}`)
	out, err := c.Accounts.Sync(ctx, "a1", v2.AccountSyncOptions{})
	if err != nil || out.BalanceSync == nil || out.BalanceSync.Status != "started" {
		t.Errorf("sync = %+v, %v", out, err)
	}
}

func TestSyncSessions_ReadsTheScores(t *testing.T) {
	c, _ := scripted(t, sessionsAnswer)
	out, err := c.SyncSessions.List(ctx, "a1", v2.SyncSessionsListOptions{Limit: 500})
	if err != nil {
		t.Fatalf("List: %v", err)
	}
	if out.Total != 2 || out.Limit != 100 || out.HasMore {
		t.Errorf("page = %+v", out)
	}
	p := out.SyncSessions[1].Performance
	if *p.TotalDuration != 90 || *p.ComplexityScore != 1.5 || p.SyncSpeedScore != nil {
		t.Errorf("performance = %+v", p)
	}
}
