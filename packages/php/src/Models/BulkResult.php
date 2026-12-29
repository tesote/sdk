<?php

declare(strict_types=1);

namespace Tesote\Sdk\Models;

/** Response from POST /v2/transactions/bulk. */
final class BulkResult
{
    /**
     * @param list<BulkAccountResult> $bulkResults
     */
    public function __construct(
        public readonly array $bulkResults,
    ) {
    }

    /**
     * @param array<string, mixed> $data
     */
    public static function fromArray(array $data): self
    {
        $rows = [];
        $results = $data['results'] ?? $data['bulk_results'] ?? null;
        foreach ((is_array($results) ? $results : []) as $entry) {
            if (is_array($entry)) {
                $rows[] = BulkAccountResult::fromArray($entry);
            }
        }

        return new self(bulkResults: $rows);
    }
}
