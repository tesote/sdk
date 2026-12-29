<?php

declare(strict_types=1);

namespace Tesote\Sdk\Models;

/** The balance update an account sync asked the bank for: started, in_progress or unavailable. */
final class BalanceSync
{
    public function __construct(
        public readonly string $status,
    ) {
    }

    /**
     * @param array<string, mixed> $data
     */
    public static function fromArray(array $data): self
    {
        return new self(status: (string) ($data['status'] ?? ''));
    }
}
