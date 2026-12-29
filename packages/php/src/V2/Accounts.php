<?php

declare(strict_types=1);

namespace Tesote\Sdk\V2;

use Tesote\Sdk\Internal\Operations;
use Tesote\Sdk\Internal\TransactionSync;
use Tesote\Sdk\Models\Account;
use Tesote\Sdk\Models\AccountList;
use Tesote\Sdk\Models\ExportFile;
use Tesote\Sdk\Models\SyncResult;
use Tesote\Sdk\Models\SyncStarted;
use Tesote\Sdk\Models\TransactionList;
use Tesote\Sdk\Transport;

/** v2 accounts: list, get, sync, transactions index, transaction sync, export. */
final class Accounts
{
    private const LIST_TTL = 60;
    private const SHOW_TTL = 300;
    private const TXN_TTL = 60;

    public function __construct(private readonly Transport $transport)
    {
    }

    /**
     * @param array{
     *     page?: int,
     *     per_page?: int,
     *     include?: string,
     *     sort?: string,
     * } $query
     */
    public function list(array $query = []): AccountList
    {
        return AccountList::fromArray(Operations::call(
            $this->transport,
            'GET /v2/accounts',
            expects: 'accounts',
            params: $query,
            opts: ['cacheTtl' => self::LIST_TTL],
        ));
    }

    public function get(string $id): Account
    {
        return Account::fromArray(Operations::call(
            $this->transport,
            'GET /v2/accounts/{account_id}',
            expects: 'account',
            ids: [$id],
            opts: ['cacheTtl' => self::SHOW_TTL],
        )['account']);
    }

    /**
     * Start a bank sync; read V2\SyncSessions for the outcome. It opens a session at the
     * bank, so it is not sent again when its answer is lost.
     */
    public function sync(string $id, ?string $idempotencyKey = null): SyncStarted
    {
        return SyncStarted::fromArray(Operations::call(
            $this->transport,
            'POST /v2/accounts/{account_id}/sync',
            expects: 'sync_session_id',
            ids: [$id],
            opts: ['idempotencyKey' => $idempotencyKey],
        ));
    }

    /**
     * To read every page, follow $list->pagination->afterId with transactions_after_id
     * while hasMore. With only transactions_before_id a page goes backwards, newest
     * first: follow beforeId.
     *
     * @param array{
     *     start_date?: string,
     *     end_date?: string,
     *     scope?: string,
     *     page?: int,
     *     per_page?: int,
     *     transactions_after_id?: string,
     *     transactions_before_id?: string,
     *     transaction_date_after?: string,
     *     transaction_date_before?: string,
     *     created_after?: string,
     *     updated_after?: string,
     *     amount_min?: float|int|string,
     *     amount_max?: float|int|string,
     *     amount?: float|int|string,
     *     status?: string,
     *     category_id?: string,
     *     counterparty_id?: string,
     *     q?: string,
     *     type?: string,
     *     reference_code?: string,
     *     external_service_id?: string,
     * } $query
     */
    public function listTransactions(string $accountId, array $query = []): TransactionList
    {
        return TransactionList::fromArray(Operations::call(
            $this->transport,
            'GET /v2/accounts/{account_id}/transactions',
            expects: 'transactions',
            ids: [$accountId],
            params: $query,
            opts: ['cacheTtl' => self::TXN_TTL],
        ));
    }

    /**
     * Export the transactions for an account as CSV or JSON.
     *
     * An export has no pages and no scope. bom starts a CSV with a byte order mark,
     * for spreadsheet programs.
     *
     * @param array{
     *     format?: 'csv'|'json',
     *     bom?: bool,
     *     start_date?: string,
     *     end_date?: string,
     *     transaction_date_after?: string,
     *     transaction_date_before?: string,
     *     created_after?: string,
     *     updated_after?: string,
     *     amount_min?: float|int|string,
     *     amount_max?: float|int|string,
     *     amount?: float|int|string,
     *     status?: string,
     *     category_id?: string,
     *     counterparty_id?: string,
     *     q?: string,
     *     type?: string,
     *     reference_code?: string,
     *     external_service_id?: string,
     * } $query
     */
    public function exportTransactions(string $accountId, array $query = []): ExportFile
    {
        $raw = Operations::download(
            $this->transport,
            'GET /v2/accounts/{account_id}/transactions/export',
            [$accountId],
            $query,
        );
        return new ExportFile(
            body: $raw['body'],
            format: (string) ($query['format'] ?? 'csv'),
            filename: self::parseFilename($raw['headers']['content-disposition'] ?? null),
        );
    }

    /**
     * What was added, modified and removed since a cursor.
     *
     * Give the nextCursor of the page before. Without a cursor, or with "now", the API
     * goes on from the position it stored for this API key and moves it, so such a call
     * is never sent twice.
     *
     * @param array{
     *     count?: int,
     *     cursor?: string|null,
     *     options?: array{include_running_balance?: bool},
     * } $body include_running_balance throws: a setting of the workspace decides.
     */
    public function syncTransactions(string $accountId, array $body = [], ?string $idempotencyKey = null): SyncResult
    {
        return TransactionSync::send(
            $this->transport,
            'POST /v2/accounts/{account_id}/transactions/sync',
            [$accountId],
            $body,
            $idempotencyKey,
        );
    }

    private static function parseFilename(?string $disposition): ?string
    {
        if ($disposition === null) {
            return null;
        }
        // why: matches both filename="name.csv" and filename=name.csv (RFC 6266 minimum).
        if (preg_match('/filename\*?=(?:"([^"]+)"|([^;\s]+))/i', $disposition, $m) === 1) {
            return $m[1] !== '' ? $m[1] : ($m[2] ?? null);
        }
        return null;
    }
}
