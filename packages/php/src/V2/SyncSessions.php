<?php

declare(strict_types=1);

namespace Tesote\Sdk\V2;

use Tesote\Sdk\Internal\Operations;
use Tesote\Sdk\Models\SyncSession;
use Tesote\Sdk\Models\SyncSessionList;
use Tesote\Sdk\Transport;

/** GET /v2/accounts/{id}/sync_sessions[/{session_id}]. */
final class SyncSessions
{
    public function __construct(private readonly Transport $transport)
    {
    }

    /**
     * @param array{
     *     limit?: int,
     *     offset?: int,
     *     status?: string,
     * } $query
     */
    public function listForAccount(string $accountId, array $query = []): SyncSessionList
    {
        $body = Operations::call(
            $this->transport,
            'GET /v2/accounts/{account_id}/sync_sessions',
            expects: 'sessions',
            ids: [$accountId],
            params: $query,
        );
        return SyncSessionList::fromArray(
            $body,
            limit: min($query['limit'] ?? SyncSessionList::DEFAULT_LIMIT, SyncSessionList::MAX_LIMIT),
            offset: $query['offset'] ?? 0,
        );
    }

    public function get(string $accountId, string $sessionId): SyncSession
    {
        return SyncSession::fromArray(Operations::call(
            $this->transport,
            'GET /v2/accounts/{account_id}/sync_sessions/{session_id}',
            expects: 'id',
            ids: [$accountId, $sessionId],
        ));
    }
}
