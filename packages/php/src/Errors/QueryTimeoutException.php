<?php

declare(strict_types=1);

namespace Tesote\Sdk\Errors;

/** 503 QUERY_TIMEOUT — too slow on the server. Narrow the query; it is not retried. */
final class QueryTimeoutException extends ServiceUnavailableException
{
}
