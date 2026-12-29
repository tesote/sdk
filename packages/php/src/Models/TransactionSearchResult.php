<?php

declare(strict_types=1);

namespace Tesote\Sdk\Models;

/** Response from GET /v2/transactions/search. */
final class TransactionSearchResult
{
    /**
     * @param list<Transaction> $transactions
     */
    public function __construct(
        public readonly array $transactions,
        public readonly int $total,
        public readonly ?SearchPagination $pagination = null,
    ) {
    }

    /**
     * @param array<string, mixed> $data
     */
    public static function fromArray(array $data): self
    {
        $transactions = [];
        foreach ((is_array($data['transactions'] ?? null) ? $data['transactions'] : []) as $entry) {
            if (is_array($entry)) {
                $transactions[] = Transaction::fromArray($entry);
            }
        }

        $pagination = is_array($data['pagination'] ?? null) ? SearchPagination::fromArray($data['pagination']) : null;

        return new self(
            transactions: $transactions,
            total: $pagination === null ? (int) ($data['total'] ?? 0) : $pagination->totalCount,
            pagination: $pagination,
        );
    }
}
