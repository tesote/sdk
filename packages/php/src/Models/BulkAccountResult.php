<?php

declare(strict_types=1);

namespace Tesote\Sdk\Models;

/**
 * One account of the answer to POST /v2/transactions/bulk.
 *
 * total counts this page, pagination->totalCount all of the account's transactions.
 */
final class BulkAccountResult
{
    /**
     * @param list<Transaction> $transactions
     */
    public function __construct(
        public readonly string $accountId,
        public readonly array $transactions,
        public readonly CursorPagination $pagination,
        public readonly int $total = 0,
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
        $pagination = is_array($data['pagination'] ?? null) ? $data['pagination'] : [];
        // why: total_count is capped by the API, so a full page is the sign that there is another.
        $perPage = (int) ($pagination['per_page'] ?? 0);
        $pagination['has_more'] ??= $perPage > 0 && count($transactions) >= $perPage;

        return new self(
            accountId: (string) ($data['account_id'] ?? ''),
            transactions: $transactions,
            pagination: CursorPagination::fromArray($pagination),
            total: (int) ($data['total'] ?? 0),
        );
    }
}
