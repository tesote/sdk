<?php

declare(strict_types=1);

namespace Tesote\Sdk\Internal;

/** The seconds that the API asks to wait before the next request. */
final class RetryAfter
{
    /**
     * From the header, else from the body; null when neither says a number.
     *
     * @param array<string, string> $headers Lowercased response headers.
     */
    public static function seconds(array $headers, string $body): ?float
    {
        $envelope = json_decode($body, true);
        $inBody = is_array($envelope) ? $envelope['retry_after'] ?? null : null;
        foreach ([$headers['retry-after'] ?? null, $inBody] as $seconds) {
            if (is_numeric($seconds) && $seconds >= 0) {
                // why: an exception has it as an int, and a larger number would wrap around when cast.
                return min((float) $seconds, 2 ** 31 - 1);
            }
        }
        return null;
    }
}
