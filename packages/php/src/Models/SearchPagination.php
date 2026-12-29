<?php

declare(strict_types=1);

namespace Tesote\Sdk\Models;

/** Pagination block of a search. With totalCapped there are more matches than totalCount. */
final class SearchPagination
{
    public function __construct(
        public readonly int $page,
        public readonly int $perPage,
        public readonly int $totalPages,
        public readonly int $totalCount,
        public readonly bool $totalCapped,
    ) {
    }

    /**
     * @param array<string, mixed> $data
     */
    public static function fromArray(array $data): self
    {
        return new self(
            page: (int) ($data['page'] ?? 0),
            perPage: (int) ($data['per_page'] ?? 0),
            totalPages: (int) ($data['total_pages'] ?? 0),
            totalCount: (int) ($data['total_count'] ?? 0),
            totalCapped: (bool) ($data['total_capped'] ?? false),
        );
    }
}
