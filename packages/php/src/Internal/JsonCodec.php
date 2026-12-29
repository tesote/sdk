<?php

declare(strict_types=1);

namespace Tesote\Sdk\Internal;

use Tesote\Sdk\Errors\ConfigException;

/**
 * JSON encode/decode with the SDK's chosen flag set and error contract.
 */
final class JsonCodec
{
    private const ENCODE_FLAGS = JSON_THROW_ON_ERROR | JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE;

    /**
     * Encode a request body, which is always an object: [] becomes {}.
     *
     * @param array<mixed> $body
     */
    public static function encode(array $body): string
    {
        if ($body === []) {
            return '{}';
        }
        try {
            return json_encode($body, self::ENCODE_FLAGS);
        } catch (\JsonException $e) {
            throw new ConfigException('Failed to JSON-encode request body: ' . $e->getMessage());
        }
    }

    /**
     * Decode an answer; an empty one (204) is null.
     *
     * @return array<mixed>|null
     *
     * @throws \JsonException when the body is not a JSON object or list
     */
    public static function decode(string $body): ?array
    {
        if ($body === '') {
            return null;
        }
        $decoded = json_decode($body, true, 512, JSON_THROW_ON_ERROR);
        if (!is_array($decoded)) {
            throw new \JsonException('not a JSON object');
        }
        return $decoded;
    }
}
