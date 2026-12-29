<?php

declare(strict_types=1);

namespace Tesote\Sdk\V1;

use Tesote\Sdk\Internal\Operations;
use Tesote\Sdk\Models\Transaction;
use Tesote\Sdk\Transport;

/** v1 transactions: lookup by id. */
final class Transactions
{
    private const SHOW_TTL = 300;

    public function __construct(private readonly Transport $transport)
    {
    }

    public function get(string $id): Transaction
    {
        return Transaction::fromArray(Operations::call(
            $this->transport,
            'GET /v1/transactions/{transaction_id}',
            expects: 'transaction',
            ids: [$id],
            opts: ['cacheTtl' => self::SHOW_TTL],
        )['transaction']);
    }
}
