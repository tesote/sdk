<?php

declare(strict_types=1);

namespace Tesote\Sdk\Models;

/**
 * One page of GET /v2/accounts/{id}/sync_sessions.
 *
 * total is the number of sessions on this page. limit and offset are the ones
 * of the request, and hasMore is true when the page is full.
 */
final class SyncSessionList
{
    public const DEFAULT_LIMIT = 50;
    /** The API gives at most this many sessions a page, also when asked for more. */
    public const MAX_LIMIT = 100;

    /**
     * @param list<SyncSession> $syncSessions
     */
    public function __construct(
        public readonly array $syncSessions,
        public readonly int $limit,
        public readonly int $offset,
        public readonly bool $hasMore,
        public readonly int $total = 0,
    ) {
    }

    /**
     * @param array<string, mixed> $data the page too when $limit and $offset are not given
     */
    public static function fromArray(array $data, ?int $limit = null, ?int $offset = null): self
    {
        $limit ??= (int) ($data['limit'] ?? 0);
        $sessions = [];
        $given = $data['sessions'] ?? $data['sync_sessions'] ?? null;
        foreach ((is_array($given) ? $given : []) as $entry) {
            if (is_array($entry)) {
                $sessions[] = SyncSession::fromArray($entry);
            }
        }

        return new self(
            syncSessions: $sessions,
            limit: $limit,
            offset: $offset ?? (int) ($data['offset'] ?? 0),
            hasMore: (bool) ($data['has_more'] ?? ($limit > 0 && count($sessions) >= $limit)),
            total: (int) ($data['total'] ?? 0),
        );
    }
}
