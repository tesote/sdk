<?php

declare(strict_types=1);

namespace Tesote\Sdk\Models;

/**
 * Result envelope returned by POST /v2/.../transactions/sync.
 *
 * cursorUsed is where this page starts; cursorResolvedFrom says how the API got
 * it: explicit, stored, window_anchor or beginning.
 */
final class SyncResult
{
    /**
     * @param list<SyncTransaction> $added
     * @param list<SyncTransaction> $modified
     * @param list<SyncRemoval>     $removed
     */
    public function __construct(
        public readonly array $added,
        public readonly array $modified,
        public readonly array $removed,
        public readonly ?string $nextCursor,
        public readonly bool $hasMore,
        public readonly ?string $cursorUsed = null,
        public readonly ?string $cursorResolvedFrom = null,
    ) {
    }

    /**
     * @param array<string, mixed> $data
     */
    public static function fromArray(array $data): self
    {
        $added = [];
        foreach ((is_array($data['added'] ?? null) ? $data['added'] : []) as $entry) {
            if (is_array($entry)) {
                $added[] = SyncTransaction::fromArray($entry);
            }
        }
        $modified = [];
        foreach ((is_array($data['modified'] ?? null) ? $data['modified'] : []) as $entry) {
            if (is_array($entry)) {
                $modified[] = SyncTransaction::fromArray($entry);
            }
        }
        $removed = [];
        foreach ((is_array($data['removed'] ?? null) ? $data['removed'] : []) as $entry) {
            if (is_array($entry)) {
                $removed[] = SyncRemoval::fromArray($entry);
            }
        }

        return new self(
            added: $added,
            modified: $modified,
            removed: $removed,
            nextCursor: isset($data['next_cursor']) ? (string) $data['next_cursor'] : null,
            hasMore: (bool) ($data['has_more'] ?? false),
            cursorUsed: isset($data['cursor_used']) ? (string) $data['cursor_used'] : null,
            cursorResolvedFrom: isset($data['cursor_resolved_from']) ? (string) $data['cursor_resolved_from'] : null,
        );
    }
}
