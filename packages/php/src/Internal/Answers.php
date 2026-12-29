<?php

declare(strict_types=1);

namespace Tesote\Sdk\Internal;

/**
 * The keys each JSON answer must have.
 *
 * Without one of them it is not the answer the SDK reads and would look empty. How a key
 * says what its value is, is written at Transport::request. bin/check_parity.py compares
 * them with the API description in spec/.
 */
final class Answers
{
    public const KEYS = [
        'GET /status' => ['status'],
        'GET /whoami' => ['client{}'],
        'GET /v1/accounts' => ['accounts[]', 'pagination.total_pages'],
        'GET /v1/accounts/{account_id}' => ['account{}'],
        'GET /v1/accounts/{account_id}/transactions' => ['transactions[]', 'pagination.has_more'],
        'GET /v1/transactions/{transaction_id}' => ['transaction{}'],
        'GET /v2/status' => ['status'],
        'GET /v2/whoami' => ['client{}'],
        'GET /v2/accounts' => ['accounts[]', 'pagination.total_pages'],
        'GET /v2/accounts/{account_id}' => ['account{}'],
        'POST /v2/accounts/{account_id}/sync' => ['sync_session_id'],
        'GET /v2/accounts/{account_id}/transactions' => ['transactions[]', 'pagination.has_more'],
        'POST /v2/accounts/{account_id}/transactions/sync' => ['added[]', 'modified[]', 'removed[]', 'has_more'],
        'GET /v2/accounts/{account_id}/sync_sessions' => ['sessions[]'],
        'GET /v2/accounts/{account_id}/sync_sessions/{session_id}' => ['id'],
        'POST /v2/transactions/sync' => ['added[]', 'modified[]', 'removed[]', 'has_more'],
        'POST /v2/transactions/bulk' => [
            'results[].account_id',
            'results[].transactions[]',
            'results[].pagination.per_page#',
        ],
        'GET /v2/transactions/search' => ['transactions[]', 'pagination.total_count'],
        'GET /v2/transactions/{transaction_id}' => ['transaction{}'],
    ];

    /**
     * The first of $keys that the answer does not have, or has as something else; null when
     * it has them all.
     *
     * Decode the answer into objects, not arrays: an array that is empty may have been {} or [].
     * One of a cache is an array; there {} counts as not whole.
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
     * @param non-empty-list<string> $path
     */
    private static function has(mixed $answer, array $path): bool
    {
        if (!self::isObject($answer)) {
            return false;
        }
        $key = array_shift($path);
        $value = ((array) $answer)[rtrim($key, '[]{}#')] ?? null;
        if (str_ends_with($key, '[]')) {
            return is_array($value) && array_is_list($value) && self::allHave($value, $path);
        }
        return match (true) {
            str_ends_with($key, '{}') => self::isObject($value),
            str_ends_with($key, '#') => (is_int($value) || is_float($value)) && $value >= 1,
            $path === [] => $value !== null,
            default => self::has($value, $path),
        };
    }

    /**
     * @param list<mixed>  $entries
     * @param list<string> $path
     */
    private static function allHave(array $entries, array $path): bool
    {
        foreach ($entries as $entry) {
            if ($path === [] ? !self::isObject($entry) : !self::has($entry, $path)) {
                return false;
            }
        }
        return true;
    }

    private static function isObject(mixed $value): bool
    {
        return $value instanceof \stdClass || (is_array($value) && !array_is_list($value));
    }
}
