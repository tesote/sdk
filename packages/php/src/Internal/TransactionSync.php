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
        $options = $body['options'] ?? [];
        if (is_array($options) && ($options['include_running_balance'] ?? false)) {
            throw new ConfigException('include_running_balance is not a parameter: a setting of the workspace decides');
        }
        if ($options === [] || $options === ['include_running_balance' => false]) {
            unset($body['options']);
        }
        $cursor = trim((string) ($body['cursor'] ?? ''));
        return SyncResult::fromArray(Operations::call(
            $transport,
            $operation,
            expects: 'added',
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
