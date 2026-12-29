<?php

declare(strict_types=1);

namespace Tesote\Sdk\Models;

/**
 * Pagination block of a transaction list. A list has afterId and beforeId, a bulk
 * result currentPage, totalPages and totalCount.
 */
final class CursorPagination
{
    public function __construct(
        public readonly bool $hasMore,
        public readonly int $perPage,
        public readonly ?string $afterId,
        public readonly ?string $beforeId,
        public readonly ?int $currentPage = null,
        public readonly ?int $totalPages = null,
        public readonly ?int $totalCount = null,
    ) {
    }

    /**
     * @param array<string, mixed> $data
     */
    public static function fromArray(array $data): self
    {
        return new self(
            hasMore: (bool) ($data['has_more'] ?? false),
            perPage: (int) ($data['per_page'] ?? 0),
            afterId: isset($data['after_id']) ? (string) $data['after_id'] : null,
            beforeId: isset($data['before_id']) ? (string) $data['before_id'] : null,
            currentPage: isset($data['current_page']) ? (int) $data['current_page'] : null,
            totalPages: isset($data['total_pages']) ? (int) $data['total_pages'] : null,
            totalCount: isset($data['total_count']) ? (int) $data['total_count'] : null,
        );
    }
}
