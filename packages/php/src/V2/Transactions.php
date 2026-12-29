<?php

declare(strict_types=1);

namespace Tesote\Sdk\V2;

use Tesote\Sdk\Errors\ConfigException;
use Tesote\Sdk\Internal\Operations;
use Tesote\Sdk\Internal\TransactionSync;
use Tesote\Sdk\Models\BulkResult;
use Tesote\Sdk\Models\SyncResult;
use Tesote\Sdk\Models\Transaction;
use Tesote\Sdk\Models\TransactionSearchResult;
use Tesote\Sdk\Transport;

/** v2 transactions: lookup, legacy sync, bulk, search. */
final class Transactions
{
    private const SHOW_TTL = 300;
    private const SEARCH_MAX_PER_PAGE = 250;
    private const BULK_MAX_PER_PAGE = 1000;

    public function __construct(private readonly Transport $transport)
    {
    }

    public function get(string $id): Transaction
    {
        return Transaction::fromArray(Operations::call(
            $this->transport,
            'GET /v2/transactions/{transaction_id}',
            ids: [$id],
            opts: ['cacheTtl' => self::SHOW_TTL],
        )['transaction']);
    }

    /**
     * V2\Accounts::syncTransactions over the older route, with the account in the body.
     *
     * @param array<string, mixed> $body account_id (or tesote_account_id), which it needs,
     *     then count and cursor as in syncTransactions.
     */
    public function sync(array $body = [], ?string $idempotencyKey = null): SyncResult
    {
        $body = Operations::nameAccount($body);
        if (trim((string) ($body['tesote_account_id'] ?? '')) === '') {
            throw new ConfigException('account_id is required');
        }
        return TransactionSync::send($this->transport, 'POST /v2/transactions/sync', [], $body, $idempotencyKey);
    }

    /**
     * One page of transactions for each of up to 100 accounts.
     *
     * limit is another name for per_page, up to 1000. offset is sent as the page, so it
     * must be a multiple of limit.
     *
     * @param array{
     *     account_ids: list<string>,
     *     page?: int,
     *     per_page?: int,
     *     limit?: int,
     *     offset?: int,
     *     start_date?: string,
     *     end_date?: string,
     * } $body
     */
    public function bulk(array $body, ?string $idempotencyKey = null): BulkResult
    {
        return BulkResult::fromArray(Operations::call(
            $this->transport,
            'POST /v2/transactions/bulk',
            params: Operations::toPage($body, self::BULK_MAX_PER_PAGE),
            // why: it only reads; POST carries the list of accounts.
            opts: ['idempotencyKey' => $idempotencyKey, 'retrySafe' => true],
        ));
    }

    /**
     * Find transactions across every account the API key can read. It needs q,
     * account_id or a filter: a page, start_date and end_date alone are none to the API,
     * which answers with an InvalidQueryException.
     *
     * limit is another name for per_page, up to 250. offset is sent as the page, so it
     * must be a multiple of limit.
     *
     * @param array{
     *     q?: string,
     *     account_id?: string,
     *     page?: int,
     *     per_page?: int,
     *     limit?: int,
     *     offset?: int,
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
     *     type?: string,
     *     reference_code?: string,
     *     external_service_id?: string,
     * } $query
     */
    public function search(array $query): TransactionSearchResult
    {
        return TransactionSearchResult::fromArray(Operations::call(
            $this->transport,
            'GET /v2/transactions/search',
            params: Operations::toPage(Operations::nameAccount($query), self::SEARCH_MAX_PER_PAGE),
        ));
    }
}
