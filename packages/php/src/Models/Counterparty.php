<?php

declare(strict_types=1);

namespace Tesote\Sdk\Models;

/** Counterparty of a transaction. The API does not send an id, so id stays null. */
final class Counterparty
{
    public function __construct(
        public readonly ?string $id,
        public readonly string $name,
        public readonly ?string $externalIdentifier = null,
        public readonly ?string $email = null,
    ) {
    }

    /**
     * @param array<string, mixed> $data
     */
    public static function fromArray(array $data): self
    {
        return new self(
            id: isset($data['id']) ? (string) $data['id'] : null,
            name: (string) ($data['name'] ?? ''),
            externalIdentifier: isset($data['external_identifier']) ? (string) $data['external_identifier'] : null,
            email: isset($data['email']) ? (string) $data['email'] : null,
        );
    }
}
