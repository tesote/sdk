<?php

declare(strict_types=1);

namespace Tesote\Sdk\Models;

/** The transfer between two of the workspace's own accounts that a synced transaction is one side of. */
final class SyncIntercompanyTransfer
{
    public function __construct(
        public readonly string $id,
        public readonly string $status,
        public readonly string $direction,
        public readonly ?string $counterpartTransactionId,
        public readonly ?string $counterpartLabel,
        public readonly ?string $counterpartBankName,
    ) {
    }

    /**
     * @param array<string, mixed> $data
     */
    public static function fromArray(array $data): self
    {
        return new self(
            id: (string) ($data['id'] ?? ''),
            status: (string) ($data['status'] ?? ''),
            direction: (string) ($data['direction'] ?? ''),
            counterpartTransactionId: isset($data['counterpart_transaction_id']) ? (string) $data['counterpart_transaction_id'] : null,
            counterpartLabel: isset($data['counterpart_label']) ? (string) $data['counterpart_label'] : null,
            counterpartBankName: isset($data['counterpart_bank_name']) ? (string) $data['counterpart_bank_name'] : null,
        );
    }
}
