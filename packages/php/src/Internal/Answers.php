<?php

declare(strict_types=1);

namespace Tesote\Sdk\Internal;

/**
 * The keys each JSON answer must have.
 *
 * Without one of them it is not the answer the SDK reads and would look empty. A dot
 * goes inside, into every entry of a list. bin/check_parity.py compares them with the
 * API description in spec/.
 */
final class Answers
{
    public const KEYS = [
        'GET /status' => ['status'],
        'GET /whoami' => ['client'],
        'GET /v1/accounts' => ['accounts', 'pagination'],
        'GET /v1/accounts/{account_id}' => ['account'],
        'GET /v1/accounts/{account_id}/transactions' => ['transactions', 'pagination'],
        'GET /v1/transactions/{transaction_id}' => ['transaction'],
        'GET /v2/status' => ['status'],
        'GET /v2/whoami' => ['client'],
        'GET /v2/accounts' => ['accounts', 'pagination'],
        'GET /v2/accounts/{account_id}' => ['account'],
        'POST /v2/accounts/{account_id}/sync' => ['sync_session_id'],
        'GET /v2/accounts/{account_id}/transactions' => ['transactions', 'pagination'],
        'POST /v2/accounts/{account_id}/transactions/sync' => ['added', 'modified', 'removed', 'has_more'],
        'GET /v2/accounts/{account_id}/sync_sessions' => ['sessions'],
        'GET /v2/accounts/{account_id}/sync_sessions/{session_id}' => ['id'],
        'POST /v2/transactions/sync' => ['added', 'modified', 'removed', 'has_more'],
        'POST /v2/transactions/bulk' => ['results.account_id', 'results.transactions', 'results.pagination.per_page'],
        'GET /v2/transactions/search' => ['transactions', 'pagination'],
        'GET /v2/transactions/{transaction_id}' => ['transaction'],
    ];

    /**
     * The first of $keys that the answer does not have, or has as null; null when it has them all.
     *
     * @param list<string> $keys
     */
    public static function missingKey(mixed $answer, array $keys): ?string
    {
        foreach ($keys as $key) {
            if (!self::has($answer, explode('.', $key))) {
                return $key;
            }
        }
        return null;
    }

    /**
     * @param list<string> $path
     */
    private static function has(mixed $value, array $path): bool
    {
        if ($path === []) {
            return $value !== null;
        }
        if (!is_array($value)) {
            return false;
        }
        $inside = $value[array_shift($path)] ?? null;
        if ($path === [] || !is_array($inside) || !array_is_list($inside)) {
            return self::has($inside, $path);
        }
        foreach ($inside as $entry) {
            if (!self::has($entry, $path)) {
                return false;
            }
        }
        return true;
    }
}
