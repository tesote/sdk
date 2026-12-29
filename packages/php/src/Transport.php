<?php

declare(strict_types=1);

namespace Tesote\Sdk;

use Tesote\Sdk\Cache\CacheBackend;
use Tesote\Sdk\Errors\ApiException;
use Tesote\Sdk\Errors\TransportException;
use Tesote\Sdk\Http\CurlErrorClassifier;
use Tesote\Sdk\Http\CurlInterface;
use Tesote\Sdk\Http\CurlResult;
use Tesote\Sdk\Internal\Answers;
use Tesote\Sdk\Internal\BackoffStrategy;
use Tesote\Sdk\Internal\CacheKey;
use Tesote\Sdk\Internal\JsonCodec;
use Tesote\Sdk\Internal\RateLimitTracker;
use Tesote\Sdk\Internal\RequestBuilder;
use Tesote\Sdk\Internal\RequestSummarizer;
use Tesote\Sdk\Internal\RetryAfter;
use Tesote\Sdk\Internal\RetryPolicy;
use Tesote\Sdk\Internal\TransportConfig;
use Tesote\Sdk\Internal\Uuid;

/**
 * Single HTTP client for the SDK. Resource clients call request() and get
 * back a parsed JSON array (or null for 204), or a typed exception.
 *
 * Owns: bearer injection, retries with exp-backoff + jitter, rate-limit
 * header capture, idempotency-key auto-gen for mutations, request-id
 * propagation into exceptions, optional TTL cache. Cross-cutting concerns
 * live in single-purpose collaborators in Tesote\Sdk\Internal\*.
 */
final class Transport
{
    public const VERSION = '0.2.0';
    public const DEFAULT_BASE_URL = 'https://equipo.tesote.com/api';

    private readonly int $maxAttempts;
    private readonly ?CacheBackend $cache;
    private readonly CurlInterface $curl;
    /** @var (callable(string, string, array<string, mixed>): void)|null */
    private $logger;

    private readonly RequestBuilder $builder;
    private readonly BackoffStrategy $backoff;
    private readonly RequestSummarizer $summarizer;
    private readonly RateLimitTracker $rateLimit;

    /**
     * @param array{
     *     apiKey?: string,
     *     baseUrl?: string,
     *     userAgent?: string,
     *     maxAttempts?: int,
     *     baseDelayMs?: int,
     *     maxDelayMs?: int,
     *     connectTimeoutMs?: int,
     *     timeoutMs?: int,
     *     cache?: CacheBackend|null,
     *     curl?: CurlInterface|null,
     *     logger?: callable|null,
     *     sleeper?: callable|null,
     * } $config
     */
    public function __construct(array $config)
    {
        $cfg = new TransportConfig($config);
        $this->maxAttempts = $cfg->maxAttempts;
        $this->cache = $cfg->cache;
        $this->curl = $cfg->curl;
        $this->logger = $cfg->logger;

        $this->builder = new RequestBuilder(
            baseUrl: $cfg->baseUrl,
            apiKey: $cfg->apiKey,
            userAgent: $cfg->userAgent,
            connectTimeoutMs: $cfg->connectTimeoutMs,
            timeoutMs: $cfg->timeoutMs,
        );
        $this->backoff = new BackoffStrategy($cfg->baseDelayMs, $cfg->maxDelayMs, $cfg->sleeper);
        $this->summarizer = new RequestSummarizer($cfg->apiKey);
        $this->rateLimit = new RateLimitTracker();
    }

    /**
     * Issue a request and return decoded JSON (or null for 204 / empty body).
     *
     * @param string                                   $method  Uppercase HTTP verb.
     * @param string                                   $path    Path relative to base URL, including version segment.
     * @param array<string, mixed>|null                $query   Scalars or lists of scalars; null values are left out.
     * @param array<mixed>|null                        $body    JSON-encodable structure.
     * @param array{
     *     idempotencyKey?: string|null,
     *     cacheTtl?: int|null,
     *     headers?: array<string, string>,
     *     retrySafe?: bool,
     *     requiredKeys?: list<string>,
     * } $opts headers: each replaces the SDK's own of the same name.
     *     retrySafe: the request may be sent again when its answer is lost. Default:
     *     true for a read (GET, HEAD), false for the rest. The API does not read
     *     Idempotency-Key, so a key does not make a request safe. Only a read is cached.
     *     requiredKeys: what the answer must have, and not as null; one without is not
     *     cached and throws a TransportException. "results[]" is a list of objects,
     *     "account{}" an object, "per_page#" a number of 1 or more, and
     *     "results[].account_id" the key account_id of every entry of results.
     *
     * @return array<mixed>|null
     */
    public function request(
        string $method,
        string $path,
        ?array $query = null,
        ?array $body = null,
        array $opts = [],
    ): ?array {
        $method = strtoupper($method);
        $url = $this->builder->buildUrl($path, $query);
        $cacheTtl = (int) ($opts['cacheTtl'] ?? 0);
        $requiredKeys = $opts['requiredKeys'] ?? [];
        $cached = $this->cache !== null && $cacheTtl > 0 && !RetryPolicy::isMutating($method);
        $authorization = $this->builder->headers($opts['headers'] ?? [], null)['Authorization'];

        if ($cached) {
            $hit = $this->cache->get(CacheKey::for($method, $url, $authorization));
            // why: an entry stored by a call that required fewer keys is no answer to this one.
            if ($hit !== null && Answers::missingKey($hit['body'], $requiredKeys) === null) {
                $this->rateLimit->record($hit['headers']);
                return is_array($hit['body']) ? $hit['body'] : null;
            }
        }

        [$result, $summary, $attempts] = $this->send($method, $path, $query, $body, $opts);
        if ($this->cache !== null && RetryPolicy::isMutating($method)) {
            // why: the server has changed, whether or not this answer can be read.
            $this->cache->delete(CacheKey::for('GET', $url, $authorization));
        }
        $unreadable = static fn (string $what, ?\Throwable $cause = null): TransportException => new TransportException(
            "$method $path: $what",
            TransportException::INVALID_RESPONSE,
            $result->status,
            $result->headers['x-request-id'] ?? null,
            null,
            null,
            $result->body,
            $summary,
            $attempts,
            $cause,
        );
        try {
            $decoded = JsonCodec::decode($result->body);
        } catch (\JsonException $e) {
            throw $unreadable('the answer is not JSON', $e);
        }
        $missing = $requiredKeys === []
            ? null
            : Answers::missingKey(json_decode($result->body), $requiredKeys);
        if ($missing !== null) {
            throw $unreadable("the answer has no valid \"$missing\"");
        }

        if ($cached) {
            $this->cache->set(CacheKey::for($method, $url, $authorization), [
                'body' => $decoded,
                'headers' => $result->headers,
                'status' => $result->status,
            ], $cacheTtl);
        }
        return $decoded;
    }

    /**
     * Like request() but returns the raw body string + response headers.
     *
     * Used by export endpoints that return CSV / pretty-printed JSON files
     * rather than the standard JSON envelope. Skips the response cache.
     *
     * @param array<string, mixed>|null $query
     * @param array<mixed>|null         $body
     * @param array{
     *     idempotencyKey?: string|null,
     *     headers?: array<string, string>,
     *     retrySafe?: bool,
     * } $opts
     *
     * @return array{body: string, headers: array<string, string>, status: int}
     */
    public function requestRaw(
        string $method,
        string $path,
        ?array $query = null,
        ?array $body = null,
        array $opts = [],
    ): array {
        [$result] = $this->send(strtoupper($method), $path, $query, $body, $opts);
        return [
            'body' => $result->body,
            'headers' => $result->headers,
            'status' => $result->status,
        ];
    }

    /**
     * Send until an answer with a 2xx status or an error that may not be retried.
     *
     * @param array<string, mixed>|null $query
     * @param array<mixed>|null         $body
     * @param array{idempotencyKey?: string|null, headers?: array<string, string>, retrySafe?: bool} $opts
     *
     * @return array{CurlResult, array<string, mixed>, int} the answer, the request summary, the attempts
     */
    private function send(string $method, string $path, ?array $query, ?array $body, array $opts): array
    {
        $url = $this->builder->buildUrl($path, $query);
        $isMutation = RetryPolicy::isMutating($method);
        $retrySafe = $opts['retrySafe'] ?? !$isMutation;

        $idempotencyKey = $opts['idempotencyKey'] ?? ($isMutation ? Uuid::v4() : null);
        $options = $this->builder->buildCurlOptions(
            $method,
            $url,
            $this->builder->headers($opts['headers'] ?? [], $idempotencyKey),
            $body !== null ? JsonCodec::encode($body) : null,
        );
        $summary = $this->summarizer->summarise($method, $path, $query, $body);

        for ($attempt = 1; ; $attempt++) {
            $result = $this->curl->execute($options);
            $this->log($method, $url, ['status' => $result->status, 'attempt' => $attempt]);

            if ($result->errno !== 0) {
                $error = CurlErrorClassifier::classify($result, $summary, $attempt);
                $again = RetryPolicy::shouldRetryTransport($result, $retrySafe);
            } else {
                $this->rateLimit->record($result->headers);
                if ($result->status >= 200 && $result->status < 300) {
                    return [$result, $summary, $attempt];
                }
                $error = ApiException::fromResponse($result->status, $result->body, $result->headers, $summary, $attempt);
                $again = RetryPolicy::shouldRetryAnswer($error, $retrySafe);
            }

            if (!$again || $attempt >= $this->maxAttempts) {
                throw $error;
            }
            $seconds = RetryAfter::seconds($result->headers, $result->body);
            $this->backoff->sleep($this->backoff->delayMs($attempt, $seconds));
        }
    }

    /**
     * @return array{limit: ?string, remaining: ?string, reset: ?string}
     */
    public function getLastRateLimit(): array
    {
        return $this->rateLimit->lastRateLimit();
    }

    public function getLastRequestId(): ?string
    {
        return $this->rateLimit->lastRequestId();
    }

    public static function generateUuidV4(): string
    {
        return Uuid::v4();
    }

    /**
     * @param array<string, mixed> $context
     */
    private function log(string $method, string $url, array $context): void
    {
        if ($this->logger === null) {
            return;
        }
        ($this->logger)($method, $url, $context);
    }
}
