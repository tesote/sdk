<?php

declare(strict_types=1);

namespace Tesote\Sdk\Internal;

use Tesote\Sdk\Errors\ApiException;
use Tesote\Sdk\Http\CurlErrorClassifier;
use Tesote\Sdk\Http\CurlResult;

/**
 * Decides whether a request may be sent again after it failed.
 *
 * $retrySafe says that a second run changes nothing the first did not. The API
 * does not read Idempotency-Key, so a key does not make a request safe.
 */
final class RetryPolicy
{
    /** The methods that change nothing on the server; any other is taken to change something. */
    private const READS = ['GET', 'HEAD'];
    private const RETRIABLE_STATUSES = [502, 503, 504];
    /** Sending these again at once cannot succeed. */
    private const FINAL_CODES = ['QUERY_TIMEOUT', 'SYNC_RATE_LIMIT_EXCEEDED'];
    /**
     * The longest wait, in seconds, that the API may ask for and the client sits out: a
     * window of its rate limit. After a longer one the exception comes at once, with
     * retryAfter.
     */
    private const MAX_RETRY_AFTER = 60;

    public static function isMutating(string $method): bool
    {
        return !in_array($method, self::READS, true);
    }

    public static function shouldRetryAnswer(ApiException $error, bool $retrySafe): bool
    {
        if (in_array($error->errorCode, self::FINAL_CODES, true) || $error->retryAfter > self::MAX_RETRY_AFTER) {
            return false;
        }
        // why: a 429 is refused before the API does anything, so any request may go again.
        return $error->httpStatus === 429
            || ($retrySafe && in_array($error->httpStatus, self::RETRIABLE_STATUSES, true));
    }

    public static function shouldRetryTransport(CurlResult $result, bool $retrySafe): bool
    {
        return $retrySafe && CurlErrorClassifier::isRetriableErrno($result->errno);
    }
}
