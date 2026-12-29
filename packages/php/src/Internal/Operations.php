<?php

declare(strict_types=1);

namespace Tesote\Sdk\Internal;

use Tesote\Sdk\Errors\ConfigException;
use Tesote\Sdk\Errors\TransportException;
use Tesote\Sdk\Transport;

/**
 * Every operation the SDK calls and every parameter name it may send with it.
 *
 * bin/check_parity.py compares the table with the API description in spec/, and
 * call() sends nothing that is not in it.
 */
final class Operations
{
    public const PARAMETERS = [
        'GET /status' => [],
        'GET /whoami' => [],
        'GET /v1/accounts' => ['page', 'per_page', 'sort', 'include'],
        'GET /v1/accounts/{account_id}' => [],
        'GET /v1/accounts/{account_id}/transactions' => [
            'start_date', 'end_date', 'scope', 'page', 'per_page',
            'transactions_after_id', 'transactions_before_id',
        ],
        'GET /v1/transactions/{transaction_id}' => [],
        'GET /v2/status' => [],
        'GET /v2/whoami' => [],
        'GET /v2/accounts' => ['page', 'per_page', 'sort', 'include'],
        'GET /v2/accounts/{account_id}' => [],
        'POST /v2/accounts/{account_id}/sync' => [],
        'GET /v2/accounts/{account_id}/transactions' => [
            'start_date', 'end_date', 'scope', 'page', 'per_page',
            'transactions_after_id', 'transactions_before_id',
            'transaction_date_after', 'transaction_date_before', 'created_after', 'updated_after',
            'amount_min', 'amount_max', 'amount', 'status', 'category_id', 'counterparty_id',
            'q', 'type', 'reference_code', 'external_service_id',
        ],
        'GET /v2/accounts/{account_id}/transactions/export' => [
            'format', 'bom', 'start_date', 'end_date',
            'transaction_date_after', 'transaction_date_before', 'created_after', 'updated_after',
            'amount_min', 'amount_max', 'amount', 'status', 'category_id', 'counterparty_id',
            'q', 'type', 'reference_code', 'external_service_id',
        ],
        'POST /v2/accounts/{account_id}/transactions/sync' => ['count', 'cursor'],
        'GET /v2/accounts/{account_id}/sync_sessions' => ['status', 'limit', 'offset'],
        'GET /v2/accounts/{account_id}/sync_sessions/{session_id}' => [],
        'POST /v2/transactions/sync' => ['tesote_account_id', 'count', 'cursor'],
        'POST /v2/transactions/bulk' => ['account_ids', 'page', 'per_page', 'start_date', 'end_date'],
        'GET /v2/transactions/search' => [
            'q', 'tesote_account_id', 'page', 'per_page', 'start_date', 'end_date',
            'transaction_date_after', 'transaction_date_before', 'created_after', 'updated_after',
            'amount_min', 'amount_max', 'amount', 'status', 'category_id', 'counterparty_id',
            'type', 'reference_code', 'external_service_id',
        ],
        'GET /v2/transactions/{transaction_id}' => [],
    ];

    /** Rows per page when neither limit nor per_page is given. */
    private const DEFAULT_PER_PAGE = 50;

    /**
     * Send the operation and return the parsed object, which must have the key $expects.
     *
     * @param list<string>         $ids    Values of the path placeholders, in order.
     * @param array<string, mixed> $params In the query of a GET, in the body of anything else.
     * @param array{idempotencyKey?: string|null, cacheTtl?: int|null, retrySafe?: bool} $opts
     *
     * @return array<string, mixed>
     */
    public static function call(
        Transport $transport,
        string $operation,
        string $expects,
        array $ids = [],
        array $params = [],
        array $opts = [],
    ): array {
        $answer = $transport->request(...self::prepare($operation, $ids, $params), opts: $opts);
        if (isset($answer[$expects])) {
            return $answer;
        }
        throw new TransportException(
            sprintf('%s answered without "%s"', $operation, $expects),
            TransportException::INVALID_RESPONSE,
            0,
            $transport->getLastRequestId(),
            null,
            null,
            null,
            null,
            1,
        );
    }

    /**
     * call() for a file: returns the body as it came.
     *
     * @param list<string>         $ids
     * @param array<string, mixed> $params
     *
     * @return array{body: string, headers: array<string, string>, status: int}
     */
    public static function download(Transport $transport, string $operation, array $ids, array $params): array
    {
        return $transport->requestRaw(...self::prepare($operation, $ids, $params));
    }

    /**
     * Give limit/offset as the page/per_page the API reads. Throws when they do not
     * name exactly one page.
     *
     * @param array<string, mixed> $params
     *
     * @return array<string, mixed>
     */
    public static function toPage(array $params, int $maxPerPage): array
    {
        if (!isset($params['limit']) && !isset($params['offset'])) {
            unset($params['limit'], $params['offset']);
            return $params;
        }
        if (isset($params['page']) || isset($params['per_page'])) {
            throw new ConfigException('give page and per_page, or limit and offset, not both');
        }
        $limit = $params['limit'] ?? self::DEFAULT_PER_PAGE;
        $offset = $params['offset'] ?? 0;
        unset($params['limit'], $params['offset']);
        if (!is_int($limit) || $limit < 1 || $limit > $maxPerPage) {
            throw new ConfigException("limit must be a whole number from 1 to $maxPerPage");
        }
        if (!is_int($offset) || $offset < 0 || $offset % $limit !== 0) {
            throw new ConfigException("offset must be a multiple of limit ($limit): the API pages by page");
        }
        return ['per_page' => $limit, 'page' => intdiv($offset, $limit) + 1] + $params;
    }

    /**
     * Give account_id its name on the wire, tesote_account_id.
     *
     * @param array<string, mixed> $params
     *
     * @return array<string, mixed>
     */
    public static function nameAccount(array $params): array
    {
        if (isset($params['account_id'])) {
            if (isset($params['tesote_account_id'])) {
                throw new ConfigException('give account_id or tesote_account_id, not both');
            }
            $params['tesote_account_id'] = $params['account_id'];
        }
        unset($params['account_id']);
        return $params;
    }

    /**
     * @param list<string>         $ids
     * @param array<string, mixed> $params
     *
     * @return array{method: string, path: string, query: ?array<string, mixed>, body: ?array<string, mixed>}
     */
    private static function prepare(string $operation, array $ids, array $params): array
    {
        [$method, $path] = explode(' ', $operation, 2);
        $given = array_filter($params, static fn (mixed $value): bool => $value !== null);
        $unknown = array_diff(array_keys($given), self::PARAMETERS[$operation]);
        if ($unknown !== []) {
            throw new ConfigException(sprintf(
                '%s has no parameter %s; the API would ignore it',
                $operation,
                implode(', ', $unknown),
            ));
        }
        foreach ($ids as $id) {
            if (trim($id) === '') {
                throw new ConfigException("$operation needs an id that is not empty");
            }
            $path = (string) preg_replace_callback('/\{\w+\}/', static fn (): string => rawurlencode($id), $path, 1);
        }
        return $method === 'GET'
            ? ['method' => $method, 'path' => $path, 'query' => self::queryText($given), 'body' => null]
            : ['method' => $method, 'path' => $path, 'query' => null, 'body' => $given];
    }

    /**
     * @param array<string, mixed> $params
     *
     * @return array<string, mixed>
     */
    private static function queryText(array $params): array
    {
        // why: http_build_query writes 1 and 0; the API reads the words.
        return array_map(
            static fn (mixed $value): mixed => is_bool($value) ? ($value ? 'true' : 'false') : $value,
            $params,
        );
    }
}
