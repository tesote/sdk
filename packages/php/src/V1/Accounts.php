<?php

declare(strict_types=1);

namespace Tesote\Sdk\V1;

use Tesote\Sdk\Internal\Operations;
use Tesote\Sdk\Models\Account;
use Tesote\Sdk\Models\AccountList;
use Tesote\Sdk\Models\TransactionList;
use Tesote\Sdk\Transport;

/** v1 accounts: list, get, list-transactions. Read-only. */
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
            'GET /v1/accounts',
            expects: 'accounts',
            params: $query,
            opts: ['cacheTtl' => self::LIST_TTL],
        ));
    }

    public function get(string $id): Account
    {
        return Account::fromArray(Operations::call(
            $this->transport,
            'GET /v1/accounts/{account_id}',
            expects: 'account',
            ids: [$id],
            opts: ['cacheTtl' => self::SHOW_TTL],
        )['account']);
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
     * } $query
     */
    public function listTransactions(string $accountId, array $query = []): TransactionList
    {
        return TransactionList::fromArray(Operations::call(
            $this->transport,
            'GET /v1/accounts/{account_id}/transactions',
            expects: 'transactions',
            ids: [$accountId],
            params: $query,
            opts: ['cacheTtl' => self::TXN_TTL],
        ));
    }
}
