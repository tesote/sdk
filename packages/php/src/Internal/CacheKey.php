<?php

declare(strict_types=1);

namespace Tesote\Sdk\Internal;

/**
 * Derives the cache key of a request.
 *
 * It holds a hash of the whole API key, so clients that share a cache backend
 * never read each other's answers. The URL includes the base URL.
 */
final class CacheKey
{
    public static function for(string $method, string $url, string $apiKey): string
    {
        return hash('sha256', $method . ' ' . $url . ' ' . hash('sha256', $apiKey));
    }
}
