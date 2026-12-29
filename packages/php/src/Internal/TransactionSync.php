<?php

declare(strict_types=1);

namespace Tesote\Sdk\Internal;

use Tesote\Sdk\Errors\ConfigException;
use Tesote\Sdk\Models\SyncResult;
use Tesote\Sdk\Transport;

/** The one call behind both routes of a transaction sync. */
final class TransactionSync
{
    /**
     * @param list<string>         $ids
     * @param array<string, mixed> $body
     */
    public static function send(
        Transport $transport,
        string $operation,
        array $ids,
        array $body,
        ?string $idempotencyKey,
    ): SyncResult {
        foreach ((array) ($body['options'] ?? []) as $name => $value) {
            // why: false asks for nothing, so there is nothing to refuse.
            if ($value !== null && $value !== false) {
                throw new ConfigException("options has no $name: " . ($name === 'include_running_balance'
                    ? 'a setting of the workspace decides'
                    : 'give it beside options'));
            }
        }
        unset($body['options']);
        $cursor = trim((string) ($body['cursor'] ?? ''));
        return SyncResult::fromArray(Operations::call(
            $transport,
            $operation,
            ids: $ids,
            params: $body,
            opts: [
                'idempotencyKey' => $idempotencyKey,
                // why: without a cursor of its own the call moves the position the API stored.
                'retrySafe' => $cursor !== '' && $cursor !== 'now',
            ],
        ));
    }
}
